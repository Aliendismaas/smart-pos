import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../account_book.dart';
import '../account_store.dart';
import '../money_account.dart';
import 'account_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/page_header.dart';
import '../../desktop/widgets/table_parts.dart';
import '../../desktop/widgets/total_card.dart';

part 'accounts_desktop.dart';

/// How much money the shop has and where. Route: /accounts.
class AccountsPage extends StatelessWidget implements DesktopLayout {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopAccounts(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: AccountBookBuilder(
          builder: (context, book) => Column(
            children: [
              InventoryHeader(
                title: tr('Cash & bank'),
                actions: [
                  HeaderAction(
                    icon: Icons.add_rounded,
                    tooltip: tr('New account'),
                    filled: true,
                    onPressed: () => editAccount(context),
                  ),
                ],
              ),
              Expanded(child: _body(context, colors, book)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, PosColors colors, AccountBook book) {
    final unchecked =
        book.accounts.where((a) => !book.isChecked(a.id)).toList();
    final entries = AccountStore.entries().take(8).toList();
    return ListView(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 4, AppSpacing.lg,
          MediaQuery.paddingOf(context).bottom + 24),
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Money in the shop'),
                style: TextStyle(
                    fontSize: 14, color: Colors.white.withValues(alpha: 0.85)),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatTzs(book.total),
                  key: const ValueKey('accounts-total'),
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
                  for (final (i, a) in MoneyAccount.main.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: HeroStatTile(
                        icon: a.kind.icon,
                        value: NumberFormat.compact()
                            .format(_kindTotal(book, a.kind)),
                        label: a.kind.label,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppButton(
          key: const ValueKey('move-money'),
          label: tr('Move money'),
          icon: Icons.swap_horiz_rounded,
          onPressed: () => moveMoney(context, EntryKind.transfer, book),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: AppButton(
                key: const ValueKey('money-in'),
                label: tr('Money in'),
                icon: Icons.south_west_rounded,
                style: AppButtonStyle.secondary,
                onPressed: () => moveMoney(context, EntryKind.moneyIn, book),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                key: const ValueKey('money-out'),
                label: tr('Money out'),
                icon: Icons.north_east_rounded,
                style: AppButtonStyle.secondary,
                onPressed: () => moveMoney(context, EntryKind.moneyOut, book),
              ),
            ),
          ],
        ),
        if (unchecked.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _CheckCard(account: unchecked.first, book: book),
        ],
        SectionTitle(tr('Accounts')),
        MenuGroup(children: [
          for (final a in book.accounts)
            MenuTile(
              key: ValueKey('account-${a.id}'),
              icon: a.kind.icon,
              title: a.name,
              subtitle: !book.isChecked(a.id)
                  ? tr('Balance not checked yet')
                  : a.number.isNotEmpty
                      ? a.number
                      : a.kind.label,
              value: formatTzs(book.balance(a.id)),
              iconColor: accountStyle(colors, a.kind).$2,
              iconBackground: accountStyle(colors, a.kind).$3,
              onTap: () => context.push('/accounts/${a.id}'),
            ),
        ]),
        if (entries.isNotEmpty) ...[
          SectionTitle(tr('Moved by hand')),
          MenuGroup(children: [
            for (final e in entries) _entry(context, colors, book, e),
          ]),
        ],
        const SizedBox(height: AppSpacing.lg),
        SectionCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 20, color: colors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Sales, refunds, credit payments, expenses and salaries '
                      'change these by themselves, by how they were paid. '
                      'Card payments go to the bank. The app is not connected '
                      'to your bank, so check the balances now and then.'),
                  style: TextStyle(
                      fontSize: 13.5, height: 1.4, color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static double _kindTotal(AccountBook book, AccountKind kind) => book.accounts
      .where((a) => a.kind == kind)
      .fold(0, (sum, a) => sum + book.balance(a.id));

  Widget _entry(BuildContext context, PosColors colors, AccountBook book,
      AccountEntry e) {
    String name(String? id) =>
        book.account(id ?? '')?.name ?? tr('another account');
    final (icon, color, soft) = switch (e.kind) {
      EntryKind.moneyIn => (
          Icons.south_west_rounded,
          colors.success,
          colors.successSoft
        ),
      EntryKind.moneyOut => (
          Icons.north_east_rounded,
          colors.coral,
          colors.coralSoft
        ),
      EntryKind.transfer => (
          Icons.swap_horiz_rounded,
          colors.accent,
          colors.accentSoft
        ),
      EntryKind.balance => (
          Icons.fact_check_outlined,
          colors.accent,
          colors.accentSoft
        ),
    };
    return MenuTile(
      icon: icon,
      title: e.kind == EntryKind.transfer
          ? '${name(e.accountId)} → ${name(e.toId)}'
          : name(e.accountId),
      subtitle: [
        DateFormat('d MMM, HH:mm').format(e.time),
        e.note.isEmpty ? entryLabel(e.kind) : e.note,
      ].join(' · '),
      value: formatTzs(e.amount),
      iconColor: color,
      iconBackground: soft,
      showChevron: false,
      onTap: () => deleteAccountEntry(context, e),
    );
  }
}

/// Asks what is in the first account nobody has checked.
class _CheckCard extends StatelessWidget {
  final MoneyAccount account;
  final AccountBook book;

  const _CheckCard({required this.account, required this.book});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return SectionCard(
      color: colors.warningSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('How much is in {account} now?', {'account': account.name}),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Type it once and the app keeps counting from there. Until '
                'then it only adds up what was recorded in the app.'),
            style: TextStyle(
                fontSize: 13.5, height: 1.35, color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          AppButton(
            key: const ValueKey('check-first'),
            label: tr('Type the balance'),
            icon: Icons.edit_outlined,
            style: AppButtonStyle.secondary,
            onPressed: () => checkBalance(context, account, book),
          ),
        ],
      ),
    );
  }
}
