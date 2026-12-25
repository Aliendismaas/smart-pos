import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/widgets/app_file_image.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../domain/entities/expense.dart';
import '../bloc/expense_bloc.dart';
import '../expense_types.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/page_header.dart';
import '../../../desktop/widgets/table_parts.dart';
import '../../../desktop/widgets/total_card.dart';

part 'expenses_desktop.dart';

/// A month of expenses: total, by type, and each one by day.
/// Route: /expenses (optionally ?month=yyyy-MM).
class ExpenseListPage extends StatefulWidget implements DesktopLayout {
  final DateTime? month;

  /// Fixed clock for tests.
  final DateTime? now;

  const ExpenseListPage({super.key, this.month, this.now});

  @override
  State<ExpenseListPage> createState() => _ExpenseListPageState();
}

/// Monthly expenses from last month not added yet this month.
List<Expense> dueThisMonth(List<Expense> expenses, DateTime now) {
  final month = monthOf(now);
  final last = DateTime(month.year, month.month - 1);
  String key(Expense e) =>
      '${e.category.trim().toLowerCase()}|${e.title.trim().toLowerCase()}';
  final added = {
    for (final e in expenses)
      if (monthOf(e.dateTime) == month) key(e),
  };
  final due = <String, Expense>{};
  for (final e in expenses) {
    if (!e.isRecurring || e.frequency != 'monthly') continue;
    if (monthOf(e.dateTime) != last || added.contains(key(e))) continue;
    final k = key(e);
    final existing = due[k];
    if (existing == null || e.dateTime.isAfter(existing.dateTime)) due[k] = e;
  }
  return due.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
}

class _ExpenseListPageState extends State<ExpenseListPage> {
  late DateTime _month = monthOf(widget.month ?? _now);
  String? _type;

  DateTime get _now => widget.now ?? DateTime.now();

  void _set(VoidCallback change) => setState(change);

  Future<void> _pickMonth() async {
    final picked = await showMonthPicker(context,
        selected: _month, now: _now, title: tr('Show expenses for'));
    if (picked != null && mounted) {
      setState(() {
        _month = picked;
        _type = null;
      });
    }
  }

  void _add({Expense? template}) =>
      context.push('/expenses/add', extra: template);

  Future<void> _open(Expense e) async {
    final action = await showAppSheet<String>(
      context: context,
      title: trData(e.title),
      subtitle: DateFormat('EEE, d MMM y · HH:mm').format(e.dateTime),
      builder: (_) => _ExpenseDetails(expense: e),
    );
    if (!mounted) return;
    if (action == 'edit') {
      context.push('/expenses/edit', extra: e);
    } else if (action == 'delete') {
      final bloc = context.read<ExpenseBloc>();
      final messenger = ScaffoldMessenger.of(context);
      final yes = await showConfirmSheet(
        context: context,
        title: tr('Delete this expense?'),
        message: '${trData(e.title)} · ${formatTzs(e.amount)}',
        actionLabel: tr('Delete'),
      );
      if (!yes) return;
      bloc.add(DeleteExpenseEvent(e.id));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(tr('Expense moved to the recycle bin')),
          backgroundColor: AppTheme.successColor,
          behavior: SnackBarBehavior.floating,
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (DesktopScope.of(context)) return _DesktopExpenses(this);
    final colors = PosColors.of(context);
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        bottom: false,
        child: BlocBuilder<ExpenseBloc, ExpenseState>(
          builder: (context, state) {
            final all = state.allExpenses;
            final inMonth = all
                .where((e) => monthOf(e.dateTime) == _month)
                .toList()
              ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
            final total = inMonth.fold<double>(0, (s, e) => s + e.amount);
            final drawer = inMonth
                .where((e) => e.fromDrawer)
                .fold<double>(0, (s, e) => s + e.amount);

            final types = <String, (double, int)>{};
            for (final e in inMonth) {
              final (amount, count) = types[e.category] ?? (0.0, 0);
              types[e.category] = (amount + e.amount, count + 1);
            }
            final byType = types.entries.toList()
              ..sort((a, b) => b.value.$1.compareTo(a.value.$1));

            final shown = _type == null
                ? inMonth
                : inMonth.where((e) => e.category == _type).toList();
            final due = _month == monthOf(_now)
                ? dueThisMonth(all, _now)
                : const <Expense>[];
            final monthLabel = DateFormat('MMMM y').format(_month);

            final days = <(DateTime, List<Expense>)>[];
            for (final e in shown) {
              final d =
                  DateTime(e.dateTime.year, e.dateTime.month, e.dateTime.day);
              if (days.isEmpty || days.last.$1 != d) days.add((d, []));
              days.last.$2.add(e);
            }

            return Column(
              children: [
                _Header(onAdd: _add),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
                    children: [
                      HeroCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  tr('Spent'),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Spacer(),
                                Flexible(
                                  flex: 8,
                                  child: Semantics(
                                    button: true,
                                    label: tr('Month: {monthLabel}', {'monthLabel': monthLabel}),
                                    excludeSemantics: true,
                                    child: HeroPill(
                                      label: monthLabel,
                                      trailingIcon:
                                          Icons.keyboard_arrow_down_rounded,
                                      onTap: _pickMonth,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: AnimatedAmount(
                                value: total,
                                format: formatTzs,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 34,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: HeroStatTile(
                                      icon: Icons.receipt_long_outlined,
                                      value: '${inMonth.length}',
                                      label: inMonth.length == 1
                                          ? tr('expense')
                                          : tr('expenses'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: HeroStatTile(
                                      icon: Icons.point_of_sale_rounded,
                                      value: formatTzs(drawer),
                                      label: tr('from the drawer'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (due.isNotEmpty) ...[
                        SectionTitle(tr('Due this month')),
                        MenuGroup(children: [
                          for (final e in due)
                            _DueRow(expense: e, onAdd: () => _add(template: e)),
                        ]),
                      ],
                      if (byType.length > 1) ...[
                        SectionTitle(tr('By type')),
                        MenuGroup(children: [
                          for (final t in byType)
                            _TypeRow(
                              type: t.key,
                              amount: t.value.$1,
                              count: t.value.$2,
                              share: total > 0 ? t.value.$1 / total : 0,
                              selected: _type == t.key,
                              onTap: () => setState(
                                  () => _type = _type == t.key ? null : t.key),
                            ),
                        ]),
                      ],
                      SectionTitle(
                        _type == null ? tr('Expenses') : tr('{type} expenses', {'type': trData(_type!)}),
                        actionLabel: _type == null ? null : tr('Show all'),
                        onAction: () => setState(() => _type = null),
                      ),
                      if (inMonth.isEmpty)
                        SectionCard(
                          child: EmptyState(
                            icon: Icons.account_balance_wallet_outlined,
                            title: tr('No expenses in {monthLabel}', {'monthLabel': monthLabel}),
                            message: tr('Record rent, salaries, transport and '
                                'other costs to see your real profit.'),
                            action: AppButton(
                              label: tr('Add expense'),
                              icon: Icons.add_rounded,
                              expand: false,
                              height: 44,
                              onPressed: _add,
                            ),
                          ),
                        )
                      else
                        for (final (day, list) in days) ...[
                          _DayHeader(day: day, now: _now, list: list),
                          MenuGroup(children: [
                            for (final e in list)
                              _ExpenseRow(expense: e, onTap: () => _open(e)),
                          ]),
                          const SizedBox(height: AppSpacing.md),
                        ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final VoidCallback onAdd;

  const _Header({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 12),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Back'),
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/manage'),
            icon: Icon(AppIcons.back,
                size: 26, color: colors.textPrimary),
          ),
          Expanded(
            child: Text(
              tr('Expenses'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppSize.pageTitle,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          HeaderAction(
            icon: Icons.add_rounded,
            tooltip: tr('Add expense'),
            filled: true,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  final DateTime day;
  final DateTime now;
  final List<Expense> list;

  const _DayHeader({required this.day, required this.now, required this.list});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final today = DateTime(now.year, now.month, now.day);
    final label = day == today
        ? tr('Today')
        : day == today.subtract(const Duration(days: 1))
            ? tr('Yesterday')
            : DateFormat('EEE, d MMM').format(day);
    final total = list.fold<double>(0, (s, e) => s + e.amount);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
          ),
          Text(
            formatTzs(total),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  final Expense expense;
  final VoidCallback onTap;

  const _ExpenseRow({required this.expense, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = expense;
    final details = [
      DateFormat('HH:mm').format(e.dateTime),
      if (e.title.trim() != e.category.trim()) trData(e.category),
      e.fromDrawer ? tr('From drawer') : paidByLabel(e.paidBy),
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            IconChip(
              icon: ExpenseTypes.iconFor(e.category),
              color: colors.coral,
              background: colors.coralSoft,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          trData(e.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (e.isRecurring) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.autorenew_rounded,
                            size: 16, color: colors.textSecondary),
                      ],
                      if (e.photoPath != null) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.photo_outlined,
                            size: 16, color: colors.textSecondary),
                      ],
                    ],
                  ),
                  Text(
                    details,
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
                  formatTzs(e.amount),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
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

class _TypeRow extends StatelessWidget {
  final String type;
  final double amount;
  final int count;
  final double share;
  final bool selected;
  final VoidCallback onTap;

  const _TypeRow({
    required this.type,
    required this.amount,
    required this.count,
    required this.share,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              IconChip(
                icon:
                    selected ? Icons.check_rounded : ExpenseTypes.iconFor(type),
                color: selected ? Colors.white : colors.accent,
                background:
                    selected ? AppTheme.primaryColor : colors.accentSoft,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trData(type),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: share.clamp(0, 1),
                        minHeight: 6,
                        backgroundColor: colors.stepperBg,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatTzs(amount),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '${(share * 100).round()}% · $count',
                    style:
                        TextStyle(fontSize: 12.5, color: colors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DueRow extends StatelessWidget {
  final Expense expense;
  final VoidCallback onAdd;

  const _DueRow({required this.expense, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          IconChip(
            icon: ExpenseTypes.iconFor(expense.category),
            color: colors.warning,
            background: colors.warningSoft,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trData(expense.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  tr('Last month {amount}', {'amount': formatTzs(expense.amount)}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppButton(
            label: tr('Add'),
            style: AppButtonStyle.tonal,
            expand: false,
            height: 40,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _ExpenseDetails extends StatelessWidget {
  final Expense expense;

  const _ExpenseDetails({required this.expense});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final e = expense;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 14, color: colors.textSecondary)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
    final photo = e.photoPath;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(tr('Amount'), formatTzs(e.amount)),
          row(tr('Spent on'), trData(e.category)),
          if (e.payMonth case final String m)
            if (DateTime.tryParse('$m-01') case final DateTime month)
              row(e.isAdvance ? tr('Advance for') : tr('Salary for'),
                  DateFormat('MMMM y').format(month)),
          row(tr('Paid by'),
              e.fromDrawer ? tr('Cash from the drawer') : paidByLabel(e.paidBy)),
          if (e.isRecurring) row(tr('Repeats'), tr('Every month')),
          if (e.description.trim().isNotEmpty) row(tr('Note'), e.description),
          if (photo != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.tile),
              child: Image(
                image: appFileImage(photo),
                height: 180,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  height: 60,
                  alignment: Alignment.center,
                  color: colors.stepperBg,
                  child: Text(tr('Photo not found'),
                      style: TextStyle(color: colors.textSecondary)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: tr('Delete'),
                  icon: Icons.delete_outline_rounded,
                  style: AppButtonStyle.dangerTonal,
                  onPressed: () => Navigator.of(context).pop('delete'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  label: tr('Edit'),
                  icon: Icons.edit_outlined,
                  onPressed: () => Navigator.of(context).pop('edit'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
