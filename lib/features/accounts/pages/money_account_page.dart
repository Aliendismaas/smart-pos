import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/detail_parts.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/total_card.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../account_book.dart';
import '../account_store.dart';
import '../money_account.dart';
import 'account_ui.dart';

/// One account: its balance and everything that changed it, day by day.
/// Route: /accounts/:id.
class MoneyAccountPage extends StatefulWidget implements DesktopLayout {
  final String id;

  const MoneyAccountPage({super.key, required this.id});

  @override
  State<MoneyAccountPage> createState() => _MoneyAccountPageState();
}

class _MoneyAccountPageState extends State<MoneyAccountPage> {
  static const _step = 14;
  int _shown = _step;

  Future<void> _delete(
      BuildContext context, MoneyAccount account, double balance) async {
    if (balance.abs() >= 0.5) {
      await showConfirmSheet(
        context: context,
        title: tr('Move its money out first'),
        message: tr('{account} still has {amount}.',
            {'account': account.name, 'amount': formatTzs(balance)}),
        actionLabel: tr('OK'),
        keepLabel: tr('Close'),
      );
      return;
    }
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Delete {name}?', {'name': account.name}),
      message: tr('Your other accounts stay as they are.'),
      actionLabel: tr('Delete'),
    );
    if (!yes) return;
    await AccountStore.deleteAccount(account);
    if (!context.mounted) return;
    context.canPop() ? context.pop() : context.go('/accounts');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    if (DesktopScope.of(context)) {
      return AccountBookBuilder(builder: (context, book) {
        final account = book.account(widget.id);
        if (account == null) {
          return DetailScaffold(
            header: DetailHeader(title: tr('Account'), backTo: '/accounts'),
            children: [
              EmptyState(
                icon: Icons.account_balance_outlined,
                title: tr('Account not found'),
                message: tr('It may have been removed on another device.'),
              ),
            ],
          );
        }
        return _desktop(context, colors, account, book);
      });
    }
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: AccountBookBuilder(
          builder: (context, book) {
            final account = book.account(widget.id);
            return Column(
              children: [
                InventoryHeader(
                  title: account?.name ?? tr('Account'),
                  actions: [
                    if (account != null)
                      HeaderAction(
                        icon: Icons.edit_outlined,
                        tooltip: tr('Edit'),
                        onPressed: () => editAccount(context, account: account),
                      ),
                  ],
                ),
                Expanded(
                  child: account == null
                      ? Center(
                          child: EmptyState(
                            icon: Icons.account_balance_outlined,
                            title: tr('Account not found'),
                            message: tr('It may have been removed on another '
                                'phone.'),
                          ),
                        )
                      : _body(context, colors, account, book),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context, PosColors colors, MoneyAccount account,
      AccountBook book) {
    final balance = book.balance(account.id);
    final days = book.days(account.id);
    final now = DateTime.now();
    final month = book.month(account.id, now);
    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                account.number.isEmpty ? account.kind.label : account.number,
                style: TextStyle(
                    fontSize: 14, color: Colors.white.withValues(alpha: 0.85)),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatTzs(balance),
                  key: const ValueKey('account-balance'),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.south_west_rounded,
                      value: formatTzs(month.moneyIn),
                      label: tr('In this month'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: HeroStatTile(
                      icon: Icons.north_east_rounded,
                      value: formatTzs(month.moneyOut),
                      label: tr('Out this month'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: AppButton(
                key: const ValueKey('check-balance'),
                label: tr('Check balance'),
                icon: Icons.fact_check_outlined,
                style: AppButtonStyle.tonal,
                onPressed: () => checkBalance(context, account, book),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                key: const ValueKey('move-from-here'),
                label: tr('Move money'),
                icon: Icons.swap_horiz_rounded,
                style: AppButtonStyle.secondary,
                onPressed: () =>
                    moveMoney(context, EntryKind.transfer, book, from: account),
              ),
            ),
          ],
        ),
        if (account.id == MoneyAccount.cashId)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              tr('Counting the drawer at End of day also corrects this '
                  'balance. Cash expenses not taken from the drawer are not '
                  'counted here.'),
              style: TextStyle(
                  fontSize: 13.5, height: 1.35, color: colors.textSecondary),
            ),
          ),
        if (days.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: SectionCard(
              child: EmptyState(
                icon: Icons.receipt_long_outlined,
                title: tr('Nothing here yet'),
                message: tr('Money that comes in or goes out will show here.'),
              ),
            ),
          ),
        for (final d in days.take(_shown)) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
            child: Row(
              children: [
                // Swahili days are long: "Jumamosi, 19 Des".
                Flexible(
                  flex: 3,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      DateFormat('EEE, d MMM').format(d.day),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      formatTzs(d.balance),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          MenuGroup(children: [
            for (final l in d.lines)
              AccountLineTile(
                line: l,
                book: book,
                onTap: l.entry == null
                    ? null
                    : () => deleteAccountEntry(context, l.entry!),
              ),
          ]),
        ],
        if (days.length > _shown) ...[
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: tr('Show more'),
            style: AppButtonStyle.secondary,
            onPressed: () => setState(() => _shown += _step),
          ),
        ],
        if (!account.isMain) ...[
          const SizedBox(height: AppSpacing.xxl),
          AppButton(
            key: const ValueKey('delete-account'),
            label: tr('Delete account'),
            icon: Icons.delete_outline_rounded,
            style: AppButtonStyle.dangerTonal,
            onPressed: () => _delete(context, account, balance),
          ),
        ],
      ],
    );
  }

  /// On a computer: the balance and this month on top, the days below.
  Widget _desktop(BuildContext context, PosColors colors, MoneyAccount account,
      AccountBook book) {
    final balance = book.balance(account.id);
    final days = book.days(account.id);
    final month = book.month(account.id, DateTime.now());
    return DetailScaffold(
      listKey: const ValueKey('account-page'),
      header: DetailHeader(
        title: account.name,
        backTo: '/accounts',
        tag: DetailTag(
          label: account.number.isEmpty
              ? account.kind.label
              : '${account.kind.label} · ${account.number}',
          color: colors.accent,
          background: colors.accentSoft,
        ),
        actions: [
          BarAction(
            key: const ValueKey('check-balance'),
            icon: Icons.fact_check_outlined,
            label: tr('Check balance'),
            onTap: () => checkBalance(context, account, book),
          ),
          BarAction(
            key: const ValueKey('account-edit'),
            icon: AppIcons.edit,
            label: tr('Edit'),
            onTap: () => editAccount(context, account: account),
          ),
        ],
        danger: account.isMain
            ? null
            : BarAction(
                key: const ValueKey('delete-account'),
                icon: AppIcons.delete,
                label: tr('Delete account'),
                onTap: () => _delete(context, account, balance),
              ),
        primary: BarAction(
          key: const ValueKey('move-from-here'),
          icon: Icons.swap_horiz_rounded,
          label: tr('Move money'),
          onTap: () =>
              moveMoney(context, EntryKind.transfer, book, from: account),
        ),
      ),
      children: [
        TotalGrid(children: [
          TotalCard(
            key: const ValueKey('account-balance'),
            icon: account.kind.icon,
            title: tr('Balance'),
            value: formatTzs(balance),
            color: colors.accent,
            tinted: true,
          ),
          TotalCard(
            key: const ValueKey('account-in'),
            icon: Icons.south_west_rounded,
            title: tr('In this month'),
            value: formatTzs(month.moneyIn),
            color: colors.success,
          ),
          TotalCard(
            key: const ValueKey('account-out'),
            icon: Icons.north_east_rounded,
            title: tr('Out this month'),
            value: formatTzs(month.moneyOut),
            color: colors.danger,
          ),
        ]),
        if (account.id == MoneyAccount.cashId) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(AppIcons.info, size: 18, color: colors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Counting the drawer at End of day also corrects this '
                      'balance. Cash expenses not taken from the drawer are not '
                      'counted here.'),
                  style: TextStyle(fontSize: 14, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        DetailPanel(
          key: const ValueKey('account-days'),
          title: tr('History'),
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
          child: days.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: tr('Nothing here yet'),
                    message:
                        tr('Money that comes in or goes out will show here.'),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final d in days.take(_shown)) ...[
                      Container(
                        color: colors.panel,
                        padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                  DateFormat('EEEE, d MMM y').format(d.day),
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: colors.textPrimary)),
                            ),
                            Text(
                                tr('Balance {amount}',
                                    {'amount': formatTzs(d.balance)}),
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textSecondary)),
                          ],
                        ),
                      ),
                      for (final l in d.lines)
                        AccountLineTile(
                          line: l,
                          book: book,
                          onTap: l.entry == null
                              ? null
                              : () => deleteAccountEntry(context, l.entry!),
                        ),
                    ],
                    if (days.length > _shown)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Center(
                          child: TextButton(
                            key: const ValueKey('account-more'),
                            onPressed: () => setState(() => _shown += _step),
                            child: Text(tr('Show more'),
                                style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.accent)),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
