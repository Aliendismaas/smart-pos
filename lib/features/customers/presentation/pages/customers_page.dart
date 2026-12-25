import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../loyalty/loyalty.dart';
import '../../../loyalty/points_ui.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../shop/presentation/bloc/shop_bloc.dart';
import '../../../staff/staff.dart';
import '../../debt_reminder.dart';
import '../../domain/customer.dart';
import '../customers_cubit.dart';
import '../widgets/customer_sheets.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../help/tips.dart';
import '../../../inventory/presentation/widgets/stock_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/detail_parts.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';

part 'customers_desktop.dart';

/// Everyone the shop sells to, and how much is owed in total.
class CustomersPage extends StatefulWidget implements DesktopLayout {
  const CustomersPage({super.key});

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String _query = '';
  bool _owingOnly = false;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _set(VoidCallback change) => setState(change);

  Future<void> _add() async {
    final created = await showCustomerForm(
      context,
      onManyAdded: (n) {
        if (!mounted) return;
        showStockMessage(context,
            trn(n, '{n} customer added', '{n} customers added'));
      },
    );
    if (created != null && mounted) {
      context.push('/customers/${created.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopCustomers(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: AccountsBuilder(builder: (context, accounts) {
          final all = accounts.values.toList()
            ..sort((a, b) => a.customer.name
                .toLowerCase()
                .compareTo(b.customer.name.toLowerCase()));
          final owing = all.where((a) => a.balance > 0.5).toList();
          final owed = owing.fold<double>(0, (sum, a) => sum + a.balance);

          final q = _query.trim().toLowerCase();
          final digits = q.replaceAll(RegExp(r'\D'), '');
          final shown = (_owingOnly ? owing : all).where((a) {
            if (q.isEmpty) return true;
            if (a.customer.name.toLowerCase().contains(q)) return true;
            final phone = a.customer.phone.replaceAll(RegExp(r'\D'), '');
            return digits.isNotEmpty && phone.contains(digits);
          }).toList();

          return Column(
            children: [
              _Header(
                title: tr('Customers'),
                actions: [
                  HeaderAction(
                    icon: Icons.person_add_alt_1_rounded,
                    tooltip: tr('Add customer'),
                    filled: true,
                    onPressed: _add,
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                  children: [
                    const TipCard(Tip.customers),
                    AppSearchField(
                      hint: tr('Search name or phone'),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    HeroCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Owed to you'),
                            style: TextStyle(
                              fontSize: 15,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: AnimatedAmount(
                              value: owed,
                              format: formatTzs,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: HeroStatTile(
                                    icon: Icons.schedule_rounded,
                                    value: '${owing.length}',
                                    label: owing.length == 1
                                        ? tr('owes money')
                                        : tr('owe money'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: HeroStatTile(
                                    icon: Icons.people_alt_outlined,
                                    value: '${all.length}',
                                    label: all.length == 1
                                        ? tr('customer')
                                        : tr('customers'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    PillToggle<bool>(
                      options: [
                        PillOption(false, tr('Everyone')),
                        PillOption(true, tr('Owe money')),
                      ],
                      value: _owingOnly,
                      onChanged: (v) => setState(() => _owingOnly = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (shown.isEmpty)
                      SectionCard(
                        child: all.isEmpty
                            ? EmptyState(
                                icon: Icons.people_alt_outlined,
                                title: tr('No customers yet'),
                                message: tr('Add customers to sell on credit and '
                                    'keep track of who owes you.'),
                                action: AppButton(
                                  label: tr('Add customer'),
                                  icon: Icons.person_add_alt_1_rounded,
                                  expand: false,
                                  height: 44,
                                  onPressed: _add,
                                ),
                              )
                            : EmptyState(
                                icon: _owingOnly && q.isEmpty
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.search_off_rounded,
                                title: _owingOnly && q.isEmpty
                                    ? tr('Nobody owes you')
                                    : tr('Nothing matches'),
                                message: _owingOnly && q.isEmpty
                                    ? tr('All credit has been paid back.')
                                    : tr('Try another name or phone number.'),
                              ),
                      )
                    else
                      SectionCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        child: Column(
                          children: [
                            for (final (i, a) in shown.indexed) ...[
                              if (i > 0)
                                Divider(height: 1, color: colors.divider),
                              CustomerRow(
                                account: a,
                                onTap: () =>
                                    context.push('/customers/${a.customer.id}'),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

/// Opens with [customerId]; shows a message when it no longer exists.
class CustomerPage extends StatelessWidget implements DesktopLayout {
  final String customerId;

  /// Fixed clock for tests.
  final DateTime? now;

  const CustomerPage({super.key, required this.customerId, this.now});

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      final account = accounts[customerId];
      if (account == null) {
        return Scaffold(
          backgroundColor: PosColors.of(context).panel,
          body: SafeArea(
            child: Column(
              children: [
                _Header(title: tr('Customer')),
                Expanded(
                  child: Center(
                    child: EmptyState(
                      icon: Icons.person_off_outlined,
                      title: tr('Customer not found'),
                      message: tr('They may have been deleted.'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      return _CustomerView(account: account, now: now);
    });
  }
}

class _Header extends StatelessWidget {
  final String title;
  final List<Widget> actions;

  const _Header({required this.title, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: () => context.goBack('/manage'),
            icon: Icon(AppIcons.back,
                size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppSize.pageTitle,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _CustomerView extends StatelessWidget {
  final CustomerAccount account;
  final DateTime? now;

  const _CustomerView({required this.account, this.now});

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _recordPayment(BuildContext context) async {
    final payment = await showRecordPaymentSheet(context, account, now: now);
    if (payment != null && context.mounted) {
      _snack(context, tr('Payment of {amount} recorded', {'amount': formatTzs(payment.amount)}));
    }
  }

  Future<void> _remind(BuildContext context) async {
    final state = context.read<ShopBloc>().state;
    final ok = await DebtReminder.send(
        account, state is ShopLoaded ? state.shop : const Shop());
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('Could not open WhatsApp')),
        backgroundColor: AppTheme.errorColor,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  /// Sets the day they said they would pay, or clears it.
  Future<void> _pickPromise(BuildContext context) async {
    final cubit = context.read<CustomersCubit>();
    final today = now ?? DateTime.now();
    final current = account.promise;
    if (current != null) {
      final change = await showAppPickerSheet<bool>(
        context: context,
        title: tr('Promised to pay'),
        options: [
          PickerOption(true, tr('Choose another day'),
              icon: Icons.event_outlined),
          PickerOption(false, tr('No date'), icon: Icons.event_busy_outlined),
        ],
      );
      if (change == null || !context.mounted) return;
      if (!change) {
        await cubit.update(account.customer.copyWith(clearPromised: true));
        return;
      }
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: current != null && current.isAfter(today) ? current : today,
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: DateTime(today.year + 2),
    );
    if (picked != null) {
      await cubit.update(account.customer.copyWith(promised: picked));
    }
  }

  Future<void> _givePoints(BuildContext context, int balance) async {
    final entry = await showGivePointsSheet(context, account.customer, balance);
    if (entry != null && context.mounted) {
      _snack(
          context,
          entry.points > 0
              ? tr('{points} given', {'points': pointsLabel(entry.points)})
              : tr('{points} taken off',
                  {'points': pointsLabel(-entry.points)}));
    }
  }

  Future<void> _deletePayment(BuildContext context, DebtPayment p) async {
    final cubit = context.read<CustomersCubit>();
    final yes = await _confirm(
      context,
      title: tr('Delete this payment?'),
      message: tr('{amount} will be added back to what '
          '{name} owes.', {'amount': formatTzs(p.amount), 'name': account.customer.name}),
      action: tr('Delete payment'),
    );
    if (yes) await cubit.deletePayment(p.id);
  }

  Future<void> _deleteCustomer(BuildContext context) async {
    final cubit = context.read<CustomersCubit>();
    final router = GoRouter.of(context);
    final yes = await _confirm(
      context,
      title: tr('Delete {name}?', {'name': account.customer.name}),
      message: tr('Their past sales stay in your records.'),
      action: tr('Delete customer'),
    );
    if (!yes) return;
    await cubit.delete(account.customer.id);
    router.pop();
  }

  @override
  Widget build(BuildContext context) => PointsBuilder(
      builder: (context, rules, points) =>
          _page(context, rules, points[account.customer.id] ?? 0));

  Widget _page(BuildContext context, LoyaltyRules rules, int points) {
    final colors = PosColors.of(context);
    final c = account.customer;
    final balance = account.balance;
    final promise = account.promise;
    final today = now ?? DateTime.now();
    final late = promise != null &&
        promise.isBefore(DateTime(today.year, today.month, today.day));
    final canGive = StaffSession.instance.can(Permission.giveRefunds);
    final history = <({DateTime time, Widget row})>[
      for (final s in account.sales)
        (
          time: s.dateTime,
          row: s.isReturn
              ? _HistoryRow(
                  icon: Icons.assignment_return_outlined,
                  color: colors.success,
                  background: colors.successSoft,
                  title: s.isPayLater ? tr('Return, taken off debt') : tr('Refund'),
                  time: s.dateTime,
                  amount: formatTzs(s.totalAmount),
                  amountColor:
                      s.isPayLater ? colors.success : colors.textPrimary,
                  onTap: () =>
                      context.push('/sales/receipt/${s.id}', extra: s),
                )
              : _HistoryRow(
            icon: s.isPayLater
                ? Icons.schedule_rounded
                : Icons.receipt_long_outlined,
            color: s.isPayLater ? colors.danger : colors.accent,
            background: s.isPayLater ? colors.dangerSoft : colors.accentSoft,
            title: s.isPayLater ? tr('Bought on credit') : tr('Paid sale'),
            time: s.dateTime,
            amount: s.isPayLater
                ? '+${formatTzs(s.totalAmount)}'
                : formatTzs(s.totalAmount),
            amountColor: s.isPayLater ? colors.danger : colors.textPrimary,
            onTap: () => context.push('/sales/receipt/${s.id}', extra: s),
          ),
        ),
      for (final p in account.payments)
        (
          time: p.time,
          row: _HistoryRow(
            icon: Icons.check_circle_outline_rounded,
            color: colors.success,
            background: colors.successSoft,
            title:
                tr('Paid · {method}', {'method': paymentLabel(p.method)}),
            subtitle: p.note,
            time: p.time,
            amount: '−${formatTzs(p.amount)}',
            amountColor: colors.success,
            onTap: () => _deletePayment(context, p),
          ),
        ),
      for (final e in LoyaltyStore.entries())
        if (e.customerId == c.id)
          (
            time: e.time,
            row: _HistoryRow(
              icon: Icons.stars_outlined,
              color: colors.accent,
              background: colors.accentSoft,
              title: e.points >= 0 ? tr('Points given') : tr('Points taken off'),
              subtitle: e.note,
              time: e.time,
              amount: '${e.points > 0 ? '+' : '−'}${e.points.abs()}',
              amountColor: colors.textPrimary,
            ),
          ),
    ]..sort((a, b) => b.time.compareTo(a.time));
    if (DesktopScope.of(context)) {
      return _DesktopCustomer(
        view: this,
        rules: rules,
        points: points,
        history: [for (final h in history) h.row],
        late: late,
        canGive: canGive,
      );
    }

    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              title: c.name,
              actions: [
                HeaderAction(
                  icon: Icons.edit_outlined,
                  tooltip: tr('Edit customer'),
                  onPressed: () => showCustomerForm(context, existing: c),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                children: [
                  SectionCard(
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      children: [
                        LetterAvatar(text: c.name, size: 60),
                        const SizedBox(height: 10),
                        if (c.phone.isNotEmpty)
                          Text(
                            c.phone,
                            style: TextStyle(
                                fontSize: 15, color: colors.textSecondary),
                          ),
                        const SizedBox(height: 14),
                        Text(
                          balance > 0.5
                              ? tr('Owes you')
                              : balance < -0.5
                                  ? tr('Paid in advance')
                                  : tr('All paid up'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color:
                                balance > 0.5 ? colors.danger : colors.success,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedAmount(
                            value: balance.abs(),
                            format: formatTzs,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: balance > 0.5
                                  ? colors.danger
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        AppButton(
                          label: tr('Record payment'),
                          icon: Icons.payments_outlined,
                          onPressed: () => _recordPayment(context),
                        ),
                        if (balance > 0.5) ...[
                          const SizedBox(height: 10),
                          AppButton(
                            key: const ValueKey('remind-debt'),
                            label: tr('Remind on WhatsApp'),
                            icon: Icons.chat_outlined,
                            style: AppButtonStyle.tonal,
                            onPressed: () => _remind(context),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (balance > 0.5) ...[
                    MenuGroup(children: [
                      MenuTile(
                        key: const ValueKey('promise'),
                        icon: Icons.event_outlined,
                        title: tr('Promised to pay'),
                        subtitle: late
                            ? tr('That day has passed')
                            : tr('You can be reminded on that day'),
                        value: promise == null
                            ? tr('No date')
                            : DateFormat('d MMM').format(promise),
                        iconColor: late ? colors.danger : colors.warning,
                        iconBackground:
                            late ? colors.dangerSoft : colors.warningSoft,
                        onTap: () => _pickPromise(context),
                      ),
                    ]),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  MenuGroup(children: [
                    if (rules.on || points != 0)
                      MenuTile(
                        key: const ValueKey('customer-points'),
                        icon: Icons.stars_outlined,
                        title: tr('Loyalty points'),
                        subtitle: tr('Worth {amount}',
                            {'amount': formatTzs(rules.worth(points))}),
                        value: formatAmount(points.toDouble()),
                        showChevron: canGive,
                        onTap:
                            canGive ? () => _givePoints(context, points) : null,
                      ),
                    MenuTile(
                      icon: Icons.shopping_bag_outlined,
                      title: tr('Total bought'),
                      value: formatTzs(account.totalSpent),
                      showChevron: false,
                    ),
                    MenuTile(
                      icon: Icons.schedule_rounded,
                      title: tr('Bought on credit'),
                      value: formatTzs(account.onCredit),
                      iconColor: colors.danger,
                      iconBackground: colors.dangerSoft,
                      showChevron: false,
                    ),
                    MenuTile(
                      icon: Icons.check_circle_outline_rounded,
                      title: tr('Paid back'),
                      value: formatTzs(account.paid),
                      iconColor: colors.success,
                      iconBackground: colors.successSoft,
                      showChevron: false,
                    ),
                  ]),
                  SectionTitle(tr('History')),
                  if (history.isEmpty)
                    SectionCard(
                      child: EmptyState(
                        icon: Icons.history_rounded,
                        title: tr('Nothing yet'),
                        message: tr('Sales to this customer and payments '
                            'they make will show here.'),
                      ),
                    )
                  else
                    MenuGroup(children: [for (final h in history) h.row]),
                  const SizedBox(height: AppSpacing.xl),
                  AppButton(
                    label: tr('Delete customer'),
                    icon: Icons.delete_outline_rounded,
                    style: AppButtonStyle.dangerTonal,
                    onPressed:
                        balance > 0.5 ? null : () => _deleteCustomer(context),
                  ),
                  if (balance > 0.5)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        tr('Customers who owe money can\'t be deleted.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String subtitle;
  final DateTime time;
  final String amount;
  final Color amountColor;
  final VoidCallback? onTap;

  const _HistoryRow({
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.time,
    required this.amount,
    required this.amountColor,
    this.onTap,
    this.subtitle = '',
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final when = DateFormat('d MMM y, HH:mm').format(time);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            IconChip(icon: icon, color: color, background: background),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle.trim().isEmpty ? when : '$when · $subtitle',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  amount,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: amountColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final yes = await showAppSheet<bool>(
    context: context,
    title: title,
    subtitle: message,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: AppButton(
              label: tr('Keep'),
              style: AppButtonStyle.secondary,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AppButton(
              label: action,
              style: AppButtonStyle.danger,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
          ),
        ],
      ),
    ),
  );
  return yes ?? false;
}
