import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/money_input.dart';
import '../../../core/utils/go_back.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/window_parts.dart';
import '../../inventory/presentation/widgets/inventory_widgets.dart';
import '../../inventory/presentation/widgets/stock_ui.dart';
import '../../shop/presentation/widgets/shop_fields.dart';
import '../../staff/staff.dart';
import '../work_store.dart';
import '../worker.dart';

part 'worker_edit_desktop.dart';

/// Adds someone the shop pays, or changes them. Routes: /workers/edit and
/// /workers/edit/:id.
class WorkerEditPage extends StatefulWidget implements DesktopLayout {
  final String? id;

  const WorkerEditPage({super.key, this.id});

  @override
  State<WorkerEditPage> createState() => _WorkerEditPageState();
}

class _WorkerEditPageState extends State<WorkerEditPage> {
  late final Worker? _old =
      widget.id == null ? null : WorkStore.worker(widget.id!);
  late final PayRate? _oldRate = _old?.rateFor(WorkStore.now());
  late final _name = TextEditingController(text: _old?.name);
  late final _phone = TextEditingController(text: _old?.phone);
  late final _amount = TextEditingController(
      text: _oldRate == null ? '' : formatAmount(_oldRate!.amount));
  late final _leave = TextEditingController(text: '${_old?.leaveDays ?? 0}');
  late PayKind _kind = _oldRate?.kind ?? PayKind.monthly;
  late DateTime _joined = _old?.joinedOn ?? dayOf(WorkStore.now());
  late DateTime? _left = _old?.leftOn;
  late String? _staffId = _old?.staffId;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _amount, _leave]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _valid =>
      _name.text.trim().isNotEmpty && (parseMoney(_amount.text) ?? 0) > 0;

  /// People with a PIN that no other worker uses.
  List<StaffMember> get _logins {
    final taken = {
      for (final w in WorkStore.workers())
        if (w.id != _old?.id) w.staffId,
    };
    return StaffSession.instance.members
        .where((m) => !taken.contains(m.id))
        .toList();
  }

  Future<void> _pickDate({required bool joining}) async {
    final today = dayOf(WorkStore.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: joining ? _joined : _left ?? today,
      firstDate: joining ? DateTime(1990) : _joined,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      helpText: joining ? tr('Joined on') : tr('Last day'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (joining) {
        _joined = picked;
        if (_left != null && _left!.isBefore(picked)) _left = null;
      } else {
        _left = picked;
      }
    });
  }

  Future<void> _pickLogin() async {
    final picked = await showAppPickerSheet<String>(
      context: context,
      title: tr('PIN login'),
      selected: _staffId ?? '',
      options: [
        PickerOption('', tr("Doesn't use the app"), icon: Icons.block_rounded),
        for (final m in _logins) PickerOption(m.id, m.name, icon: m.role.icon),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() {
      _staffId = picked.isEmpty ? null : picked;
      final member = StaffSession.instance.store.byId(picked);
      if (member != null && _name.text.trim().isEmpty) {
        _name.text = member.name;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final now = WorkStore.now();
    final rate = PayRate(_kind, parseMoney(_amount.text)!);
    final leave = int.tryParse(_leave.text) ?? 0;
    final old = _old;
    final Worker saved;
    if (old == null) {
      saved = Worker.create(
        name: _name.text,
        phone: _phone.text,
        rate: rate,
        leaveDays: leave,
        joinedOn: _joined,
        staffId: _staffId,
        now: now,
      );
    } else {
      final w = old.copyWith(
        name: _name.text,
        phone: _phone.text,
        leaveDays: leave,
        joinedOn: _joined,
        leftOn: _left,
        back: _left == null,
        staffId: _staffId,
        unlink: _staffId == null,
      );
      saved = rate == _oldRate ? w : w.withRate(rate, now);
    }
    await WorkStore.saveWorker(saved);
    if (!mounted) return;
    showStockMessage(context,
        old == null ? tr('{name} added', {'name': saved.name}) : tr('Saved'));
    context.canPop() ? context.pop() : context.go('/workers');
  }

  Future<void> _delete() async {
    final w = _old!;
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Delete {name}?', {'name': w.name}),
      message: tr('For someone added by mistake. If they stopped working '
          'here, set their last day instead, so you keep their days and '
          'payments.'),
      actionLabel: tr('Delete'),
    );
    if (!yes) return;
    await WorkStore.deleteWorker(w);
    if (mounted) context.go('/workers');
  }

  void _set(VoidCallback change) => setState(change);

  String _payNote(double amount, PayRate rate, DateTime now, String month) => [
        if (_kind == PayKind.daily)
          tr('Paid for each day marked present; a half day '
              'is half.')
        else if (amount > 0)
          tr(
              'A day not worked takes off {amount} '
              '(1/{days} of the salary).',
              {
                'amount': formatTzs(
                    (amount / daysInMonth(now)).roundToDouble()),
                'days': daysInMonth(now),
              })
        else
          tr('Days marked absent are taken off the salary.'),
        if (_oldRate != null && rate != _oldRate)
          tr(
              'Counts from {month}; earlier months stay as '
              'they were.',
              {'month': month}),
      ].join(' ');

  String? _joinNote(DateTime now, String month) {
    if (_old != null) return null;
    if (_joined.isBefore(DateTime(now.year, now.month))) {
      return tr(
          'What you owe them is counted from '
          '{month} on.',
          {'month': month});
    }
    if (_joined.day > 1) {
      return tr(
          'Started before this day? Change it, so '
          'all of {month} counts.',
          {'month': month});
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final now = WorkStore.now();
    final amount = parseMoney(_amount.text) ?? 0;
    final rate = PayRate(_kind, amount);
    final month = DateFormat('MMMM').format(now);
    final missing = widget.id != null && _old == null;
    final login =
        _staffId == null ? null : StaffSession.instance.store.byId(_staffId!);
    String date(DateTime d) => DateFormat('d MMM y').format(d);
    if (DesktopScope.of(context)) {
      return _DesktopWorkerEdit(
        page: this,
        missing: missing,
        login: login,
        payNote: _payNote(amount, rate, now, month),
        joinNote: _joinNote(now, month),
        date: date,
      );
    }

    return Scaffold(
      backgroundColor: colors.panel,
      bottomNavigationBar: missing
          ? null
          : Container(
              decoration: BoxDecoration(
                color: colors.panel,
                border: Border(top: BorderSide(color: colors.divider)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: AppButton(
                    label: _old == null ? tr('Add worker') : tr('Save changes'),
                    icon: Icons.check_rounded,
                    onPressed: _valid && !_saving ? _save : null,
                  ),
                ),
              ),
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            InventoryHeader(title: _old?.name ?? tr('Add worker')),
            Expanded(
              child: missing
                  ? Center(
                      child: EmptyState(
                        icon: Icons.person_off_outlined,
                        title: tr('Worker not found'),
                      ),
                    )
                  : ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 8, AppSpacing.lg, 24),
                      children: [
                        if (StaffSession.instance.enabled) ...[
                          PickInput(
                            key: const ValueKey('worker-login'),
                            icon: Icons.pin_outlined,
                            label: tr('PIN login'),
                            value: login?.name ?? tr("Doesn't use the app"),
                            onTap: _pickLogin,
                          ),
                          _Hint(login == null
                              ? tr('Choose their PIN login so they can clock '
                                  'in and out themselves.')
                              : tr('They can clock in and out themselves '
                                  'after typing their PIN.')),
                        ],
                        TextField(
                          key: const ValueKey('worker-name'),
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => setState(() {}),
                          decoration: shopField(
                              context, tr('Name'), tr('e.g. Neema'),
                              icon: Icons.person_outline_rounded),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: shopField(context, tr('WhatsApp number'),
                              tr('Optional, for the salary slip'),
                              icon: Icons.phone_outlined),
                        ),
                        SectionTitle(tr('Pay')),
                        PillToggle<PayKind>(
                          options: [
                            PillOption(PayKind.monthly, tr('Monthly salary')),
                            PillOption(PayKind.daily, tr('Daily wage')),
                          ],
                          value: _kind,
                          onChanged: (k) => setState(() => _kind = k),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        MoneyInput(
                          key: const ValueKey('worker-pay'),
                          controller: _amount,
                          label: _kind == PayKind.monthly
                              ? tr('Salary a month')
                              : tr('Pay a day'),
                          onChanged: () => setState(() {}),
                        ),
                        _Hint(_payNote(amount, rate, now, month)),
                        TextField(
                          key: const ValueKey('worker-leave'),
                          controller: _leave,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: shopField(
                              context, tr('Paid leave days a month'), '0',
                              icon: Icons.beach_access_outlined),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        PickInput(
                          icon: Icons.calendar_today_outlined,
                          label: tr('Joined on'),
                          value: date(_joined),
                          onTap: () => _pickDate(joining: true),
                        ),
                        if (_joinNote(now, month) case final note?)
                          _Hint(note),
                        if (_old != null) ...[
                          SectionTitle(tr('Stopped working here?')),
                          MenuGroup(children: [
                            MenuTile(
                              key: const ValueKey('worker-left'),
                              icon: Icons.person_off_outlined,
                              title: tr('Last day'),
                              subtitle: _left == null
                                  ? tr('Still works here')
                                  : tr('Pay stops after this day'),
                              value: _left == null ? null : date(_left!),
                              trailing: _left == null
                                  ? null
                                  : IconButton(
                                      tooltip: tr('Still works here'),
                                      onPressed: () =>
                                          setState(() => _left = null),
                                      icon: Icon(Icons.close_rounded,
                                          size: 20,
                                          color: colors.textSecondary),
                                    ),
                              showChevron: _left == null,
                              onTap: () => _pickDate(joining: false),
                            ),
                          ]),
                          const SizedBox(height: AppSpacing.lg),
                          AppButton(
                            key: const ValueKey('worker-delete'),
                            label: tr('Delete'),
                            icon: Icons.delete_outline_rounded,
                            style: AppButtonStyle.dangerTonal,
                            onPressed: _delete,
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  final String text;

  const _Hint(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
      child: Text(
        text,
        style: TextStyle(
            fontSize: 13.5,
            height: 1.35,
            color: PosColors.of(context).textSecondary),
      ),
    );
  }
}
