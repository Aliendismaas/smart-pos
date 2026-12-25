import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/widgets/app_file_image.dart';
import '../../../../core/utils/on_web.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/pos_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../../core/utils/go_back.dart';
import '../../../../core/widgets/ui/app_ui.dart';
import '../../../desktop/desktop_frame.dart';
import '../../../desktop/widgets/window_parts.dart';
import '../../../product/presentation/product_catalog.dart';
import '../../../sales/presentation/widgets/payment_style.dart';
import '../../domain/entities/expense.dart';
import '../bloc/expense_bloc.dart';
import '../expense_types.dart';
import '../../../../core/l10n/l10n.dart';

part 'add_expense_desktop.dart';

/// Records an expense, or edits [expense]. [template] pre-fills a new one
/// (e.g. this month's rent from last month's).
class AddExpensePage extends StatefulWidget implements DesktopLayout {
  final Expense? expense;
  final Expense? template;

  /// Fixed clock for tests.
  final DateTime? now;

  const AddExpensePage({super.key, this.expense, this.template, this.now});

  @override
  State<AddExpensePage> createState() => _AddExpensePageState();
}

class _AddExpensePageState extends State<AddExpensePage> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _type;
  String _paidBy = 'Cash';
  bool _fromDrawer = true;
  bool _repeats = false;
  late DateTime _date;
  String? _photoPath;

  Expense? get _editing => widget.expense;
  bool get _isSalary => _editing?.isSalary ?? false;
  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final source = widget.expense ?? widget.template;
    _date = widget.expense?.dateTime ?? _now;
    if (source != null) {
      _amount.text = formatAmount(source.amount);
      _type = source.category.trim().isEmpty ? null : source.category.trim();
      // The type is shown on its own; only a different title is a note.
      final title = source.title.trim();
      _note.text = title == _type ? '' : title;
      _paidBy = source.paidBy;
      _fromDrawer = source.paidBy == 'Cash' &&
          (widget.expense == null || source.fromDrawer);
      _repeats = source.isRecurring;
      _photoPath = widget.expense?.photoPath;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _value {
    final clean = _amount.text.replaceAll(',', '').trim();
    return clean.isEmpty ? null : double.tryParse(clean);
  }

  bool get _canSave => (_value ?? 0) > 0 && _type != null;

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.errorColor : AppTheme.successColor,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _pickType() async {
    var wantsNew = false;
    final expenses = context.read<ExpenseBloc>().state.allExpenses;
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('Spent on'),
      selected: _type,
      options: [
        for (final t in ExpenseTypes.all(expenses))
          PickerOption(t.name, trData(t.name), icon: t.icon),
      ],
      actionLabel: tr('New type'),
      onAction: () => wantsNew = true,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _type = picked);
    } else if (wantsNew) {
      await _newType();
    }
  }

  Future<void> _newType() async {
    final name = await showTextPromptSheet(
      context: context,
      title: tr('New type'),
      hint: tr('e.g. Security guard'),
      actionLabel: tr('Add type'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await ExpenseTypes.add(name);
    setState(() => _type = name.trim());
  }

  void _set(VoidCallback change) => setState(change);

  Future<void> _pickPaidBy() async {
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('Paid by'),
      selected: _paidBy,
      options: [
        for (final (value, label) in expensePaidBy)
          PickerOption(value, tr(label),
              icon: PaymentStyle.of(context, value).icon),
      ],
    );
    if (picked != null && mounted) {
      setState(() {
        _paidBy = picked;
        _fromDrawer = picked == 'Cash';
      });
    }
  }

  Future<void> _pickDate() async {
    final today = DateTime(_now.year, _now.month, _now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(_now) ? today : _date,
      firstDate: DateTime(2020),
      lastDate: today,
    );
    if (picked != null && mounted) {
      setState(() => _date = DateTime(
          picked.year, picked.month, picked.day, _date.hour, _date.minute));
    }
  }

  Future<void> _pickPhoto() async {
    final colors = PosColors.of(context);
    final choice = await showAppSheet<Object>(
      context: context,
      title: tr("Photo of the supplier's bill"),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: MenuGroup(children: [
          if (!onComputer)
          MenuTile(
            icon: Icons.photo_camera_outlined,
            title: tr('Take photo'),
            showChevron: false,
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
          ),
          MenuTile(
            icon: Icons.photo_library_outlined,
            title: tr('Choose from library'),
            showChevron: false,
            onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
          ),
          if (_photoPath != null)
            MenuTile(
              icon: Icons.delete_outline_rounded,
              title: tr('Remove photo'),
              iconColor: colors.danger,
              iconBackground: colors.dangerSoft,
              showChevron: false,
              onTap: () => Navigator.of(sheetContext).pop(false),
            ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == false) {
      setState(() => _photoPath = null);
      return;
    }
    try {
      final path = await ProductPhotos.pick(choice as ImageSource);
      if (path != null && mounted) setState(() => _photoPath = path);
    } on ProductPhotoException catch (e) {
      if (mounted) _snack(e.message, error: true);
    }
  }

  void _save() {
    final value = _value;
    final type = _type;
    if (value == null || value <= 0 || type == null) return;
    final old = _editing;
    final note = _note.text.trim();
    // A new expense dated today gets the current time; another day keeps
    // the time it was opened with.
    final today = _now;
    final date = old == null &&
            _date.year == today.year &&
            _date.month == today.month &&
            _date.day == today.day
        ? today
        : _date;
    final keepsFrequency =
        _repeats && (old?.isRecurring ?? false) && old!.frequency != 'none';
    final expense = Expense(
      id: old?.id ?? const Uuid().v4(),
      title: note.isEmpty ? type : note,
      description: old?.description ?? '',
      amount: value,
      dateTime: date,
      category: type,
      type: _repeats ? 'recurring' : 'unplanned',
      frequency:
          keepsFrequency ? old.frequency : (_repeats ? 'monthly' : 'none'),
      customPeriodDays: keepsFrequency ? old.customPeriodDays : null,
      paidBy: _paidBy,
      fromDrawer: _paidBy == 'Cash' && _fromDrawer,
      photoPath: _photoPath,
      workerId: old?.workerId,
      payMonth: old?.payMonth,
      isAdvance: old?.isAdvance ?? false,
      // Paid some other way now: no longer from that account.
      accountId: old != null &&
              old.paidBy == _paidBy &&
              old.fromDrawer == (_paidBy == 'Cash' && _fromDrawer)
          ? old.accountId
          : null,
    );
    if (old?.photoPath != null && old!.photoPath != _photoPath) {
      ProductPhotos.delete(old.photoPath);
    }
    context.read<ExpenseBloc>().add(AddExpenseEvent(expense));
    _snack(old == null
        ? tr('Expense of {amount} recorded', {'amount': formatTzs(value)})
        : tr('Expense updated'));
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/expenses');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final today = _now;
    final isToday = _date.year == today.year &&
        _date.month == today.month &&
        _date.day == today.day;
    final dateLabel = isToday
        ? tr('Today · {date}', {'date': DateFormat('d MMM y').format(_date)})
        : DateFormat('EEE, d MMM y').format(_date);
    final payStyle = PaymentStyle.of(context, _paidBy);
    if (DesktopScope.of(context)) {
      return _DesktopExpense(page: this, dateLabel: dateLabel);
    }

    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.panel,
          border: Border(top: BorderSide(color: colors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: AppButton(
              label: _editing == null ? tr('Save expense') : tr('Save changes'),
              icon: Icons.check_rounded,
              height: 56,
              onPressed: _canSave ? _save : null,
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, AppSpacing.lg, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/expenses'),
                    icon: Icon(AppIcons.back,
                        size: 26, color: colors.textPrimary),
                  ),
                  Expanded(
                    child: Text(
                      _editing == null ? tr('Add expense') : tr('Edit expense'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppSize.pageTitle,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 4, AppSpacing.lg, AppSpacing.xl),
                children: [
                  _Label(tr('Amount spent')),
                  _AmountField(
                    controller: _amount,
                    autofocus: _editing == null && widget.template == null,
                    onChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _Label(tr('Spent on')),
                  _SelectRow(
                    semanticsLabel: tr('Spent on: {type}',
                        {'type': _type == null ? tr('Choose a type') : trData(_type!)}),
                    icon: _type == null
                        ? Icons.category_outlined
                        : ExpenseTypes.iconFor(_type!),
                    value: _type == null ? tr('Choose a type') : trData(_type!),
                    placeholder: _type == null,
                    trailing: _isSalary
                        ? Icons.lock_outline_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    onTap: _isSalary ? null : _pickType,
                  ),
                  if (_isSalary)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        tr('This is a salary payment. Changing the amount '
                            'changes what is left to pay them.'),
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  _Label(tr('Paid by')),
                  _SelectRow(
                    semanticsLabel: tr('Paid by: {paidBy}', {'paidBy': paidByLabel(_paidBy)}),
                    icon: payStyle.icon,
                    iconColor: payStyle.color,
                    value: paidByLabel(_paidBy),
                    onTap: _pickPaidBy,
                  ),
                  if (_paidBy == 'Cash') ...[
                    const SizedBox(height: AppSpacing.sm),
                    _SwitchRow(
                      title: tr('Taken from the cash drawer'),
                      subtitle: tr('End of day will expect this much less cash'),
                      value: _fromDrawer,
                      onChanged: (v) => setState(() => _fromDrawer = v),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  _Label(tr('Date')),
                  _SelectRow(
                    semanticsLabel: tr('Date: {dateLabel}', {'dateLabel': dateLabel}),
                    icon: Icons.calendar_today_outlined,
                    value: dateLabel,
                    trailing: Icons.chevron_right_rounded,
                    onTap: _pickDate,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _Label(tr('Note')),
                  TextField(
                    controller: _note,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(fontSize: 16, color: colors.textPrimary),
                    decoration:
                        _fieldDecoration(colors, tr('Note (e.g. October rent)')),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (!_isSalary) ...[
                    _SwitchRow(
                      title: tr('Repeats every month'),
                      subtitle: tr('Reminds you to add it next month'),
                      value: _repeats,
                      onChanged: (v) => setState(() => _repeats = v),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _PhotoRow(path: _photoPath, onTap: _pickPhoto),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(PosColors colors, String hint) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: color, width: 1.5),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: colors.textMuted),
    filled: true,
    fillColor: colors.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    border: border(colors.border),
    enabledBorder: border(colors.border),
    focusedBorder: border(colors.accent),
  );
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: PosColors.of(context).textSecondary,
        ),
      ),
    );
  }
}

class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final bool autofocus;
  final VoidCallback onChanged;

  const _AmountField({
    required this.controller,
    required this.autofocus,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      label: tr('Amount spent'),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
        ],
        onChanged: (_) => onChanged(),
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          color: colors.textPrimary,
        ),
        decoration: _fieldDecoration(colors, '0').copyWith(
          prefixText: 'TZS  ',
          prefixStyle: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: colors.textSecondary,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        ),
      ),
    );
  }
}

class _SelectRow extends StatelessWidget {
  final String semanticsLabel;
  final IconData icon;
  final Color? iconColor;
  final String value;
  final bool placeholder;
  final IconData trailing;
  final VoidCallback? onTap;

  const _SelectRow({
    required this.semanticsLabel,
    required this.icon,
    required this.value,
    required this.onTap,
    this.iconColor,
    this.placeholder = false,
    this.trailing = Icons.keyboard_arrow_down_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Material(
        color: colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          side: BorderSide(color: colors.border, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
              child: Row(
                children: [
                  Icon(icon,
                      size: 22,
                      color: placeholder
                          ? colors.textMuted
                          : iconColor ?? colors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight:
                            placeholder ? FontWeight.w400 : FontWeight.w600,
                        color:
                            placeholder ? colors.textMuted : colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(trailing, color: colors.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Material(
      color: colors.card,
      borderRadius: BorderRadius.circular(AppRadius.field),
      clipBehavior: Clip.antiAlias,
      child: MergeSemantics(
        child: InkWell(
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                            fontSize: 13, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: value,
                  onChanged: onChanged,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppTheme.primaryColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoRow extends StatelessWidget {
  final String? path;
  final VoidCallback onTap;

  const _PhotoRow({required this.path, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final p = path;
    return SectionCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.chip),
            child: p == null
                ? const IconChip(icon: Icons.receipt_long_outlined, size: 52)
                : Image(
                    image: appFileImage(p),
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const IconChip(
                        icon: Icons.broken_image_outlined, size: 52),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p == null ? tr('Add a photo of the bill') : tr('Bill photo added'),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                Text(
                  p == null
                      ? tr('Optional, keeps proof of the cost')
                      : tr('Tap to change'),
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          Icon(p == null ? Icons.add_a_photo_outlined : Icons.edit_outlined,
              color: colors.accent),
        ],
      ),
    );
  }
}
