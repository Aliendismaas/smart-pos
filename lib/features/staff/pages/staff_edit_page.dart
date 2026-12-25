import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/sync_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/utils/go_back.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../desktop/desktop_frame.dart';
import '../../desktop/widgets/window_parts.dart';
import '../../shop/presentation/widgets/shop_fields.dart';
import '../staff.dart';
import '../../../core/l10n/l10n.dart';

part 'staff_edit_desktop.dart';

/// Add or change a person. Routes: /staff/edit (new), /staff/edit/:id,
/// `?setup=1` creates the owner (turns PIN login on), `?reset=1` asks the
/// owner for a new PIN after a forgotten one.
class StaffEditPage extends StatefulWidget implements DesktopLayout {
  final String? id;
  final bool setup;
  final bool reset;

  const StaffEditPage({
    super.key,
    this.id,
    this.setup = false,
    this.reset = false,
  });

  @override
  State<StaffEditPage> createState() => _StaffEditPageState();
}

class _StaffEditPageState extends State<StaffEditPage> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  final _repeat = TextEditingController();
  StaffMember? _member;
  StaffRole _role = StaffRole.cashier;
  bool _active = true;
  bool _saving = false;

  StaffSession get _session => StaffSession.instance;
  bool get _isNew => _member == null;
  bool get _isOwner => widget.setup || _member?.role == StaffRole.owner;
  bool get _isMe => _member != null && _member!.id == _session.current?.id;

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    _member = id == null ? null : _session.store.byId(id);
    final m = _member;
    if (m != null) {
      _name.text = m.name;
      _role = m.role;
      _active = m.active;
    } else if (widget.setup) {
      _role = StaffRole.owner;
      _name.text = SyncService.userName;
    }
    for (final c in [_name, _pin, _repeat]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _pin, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _pinNeeded => _isNew || widget.reset;

  void _set(VoidCallback change) => setState(change);

  String? get _nameError {
    final name = _name.text.trim().toLowerCase();
    if (name.isEmpty) return null;
    final taken = _session.members
        .any((m) => m.id != _member?.id && m.name.trim().toLowerCase() == name);
    return taken ? tr('Someone already has this name') : null;
  }

  String? get _pinError {
    final pin = _pin.text;
    if (pin.isEmpty) return null;
    if (!StaffMember.validPin(pin)) return tr('Use 4 to 6 numbers');
    return null;
  }

  String? get _repeatError {
    if (_repeat.text.isEmpty || _pinError != null) return null;
    return _repeat.text == _pin.text ? null : tr("The PINs don't match");
  }

  bool get _valid {
    if (_name.text.trim().isEmpty || _nameError != null) return false;
    final changingPin = _pin.text.isNotEmpty || _repeat.text.isNotEmpty;
    if (_pinNeeded || changingPin) {
      return StaffMember.validPin(_pin.text) && _repeat.text == _pin.text;
    }
    return true;
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final pin = _pin.text.isEmpty ? null : _pin.text;
    final m = _member;
    final saved = m == null
        ? StaffMember.create(name: _name.text, role: _role, pin: pin!)
        : m.copyWith(
            name: _name.text,
            role: m.role == StaffRole.owner ? StaffRole.owner : _role,
            pin: pin,
            active: m.role == StaffRole.owner ? true : _active,
          );
    // Signed in first: once the owner is saved PIN login is on, and nobody
    // signed in would lock the till.
    if (widget.setup || widget.reset) _session.signInAs(saved);
    await _session.store.save(saved);
    _session.refresh();
    // The router re-checks the route on a session change; navigating in the
    // same frame would be undone by that.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    showSuccessBurst(
      context,
      title: widget.setup
          ? tr('PIN login is on')
          : widget.reset
              ? tr('New PIN saved')
              : _isNew
                  ? tr('{name} added', {'name': saved.name})
                  : tr('Saved'),
      subtitle: widget.setup ? tr('Now add your staff') : null,
    );
    if (widget.reset) {
      context.go('/home');
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/staff');
    }
  }

  Future<void> _remove() async {
    final m = _member!;
    final yes = await showConfirmSheet(
      context: context,
      title: tr('Remove {name}?', {'name': m.name}),
      message: tr('{name} will no longer be able to sign in. Their past sales '
          'still show their name.', {'name': m.name}),
      actionLabel: tr('Remove'),
    );
    if (!yes) return;
    await _session.store.delete(m.id);
    _session.refresh();
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) context.goBack('/staff');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final title = widget.setup
        ? tr('Your owner PIN')
        : widget.reset
            ? tr('Choose a new PIN')
            : _isNew
                ? tr('Add staff')
                : _member!.name;
    if (DesktopScope.of(context)) {
      return _DesktopStaffEdit(page: this, title: title);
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
              label: widget.setup
                  ? tr('Turn on PIN login')
                  : _isNew
                      ? tr('Add')
                      : tr('Save changes'),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
              child: Row(
                children: [
                  if (!widget.reset)
                    IconButton(
                      tooltip: tr('Back'),
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go('/staff'),
                      icon: Icon(AppIcons.back,
                          size: 26, color: colors.textPrimary),
                    )
                  else
                    const SizedBox(width: 16),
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
                ],
              ),
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page, 8, AppSpacing.page, 24),
                children: [
                  if (widget.setup) ...[
                    Text(
                      tr('You are the owner. Your PIN opens everything, '
                      "including staff and shop settings. Don't share it."),
                      style: TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: colors.textSecondary),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  TextField(
                    key: const ValueKey('staff-name'),
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: shopField(context, tr('Name'), tr('e.g. Neema'),
                            icon: Icons.person_outline_rounded)
                        .copyWith(errorText: _nameError),
                  ),
                  if (!_isOwner) ...[
                    SectionTitle(tr('Role')),
                    PillToggle<StaffRole>(
                      options: [
                        PillOption(StaffRole.cashier, tr('Cashier')),
                        PillOption(StaffRole.manager, tr('Manager')),
                      ],
                      value: _role,
                      onChanged: (r) => setState(() => _role = r),
                    ),
                    const SizedBox(height: 8),
                    SwapIn(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _role.description,
                        key: ValueKey(_role),
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary),
                      ),
                    ),
                  ],
                  SectionTitle(_pinNeeded ? tr('PIN') : tr('Change PIN')),
                  if (!_pinNeeded)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        tr('Leave empty to keep the current PIN.'),
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary),
                      ),
                    ),
                  _pinField(
                      'staff-pin',
                      _pin,
                      _pinNeeded ? tr('PIN (4 to 6 numbers)') : tr('New PIN'),
                      _pinError),
                  const SizedBox(height: AppSpacing.md),
                  _pinField(
                      'staff-repeat', _repeat, tr('Repeat the PIN'), _repeatError),
                  if (!_isNew && !_isOwner && !_isMe) ...[
                    const SizedBox(height: AppSpacing.lg),
                    MenuGroup(children: [
                      MenuTile(
                        icon: Icons.login_rounded,
                        title: tr('Can sign in'),
                        subtitle: _active
                            ? tr('Shown on the lock screen')
                            : tr('Hidden until you turn this on'),
                        showChevron: false,
                        trailing: Switch.adaptive(
                          value: _active,
                          onChanged: (v) => setState(() => _active = v),
                        ),
                      ),
                    ]),
                    const SizedBox(height: AppSpacing.lg),
                    AppButton(
                      label: tr('Remove'),
                      icon: Icons.person_remove_outlined,
                      style: AppButtonStyle.dangerTonal,
                      onPressed: _remove,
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

  Widget _pinField(
          String key, TextEditingController c, String label, String? error) =>
      TextField(
        key: ValueKey(key),
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(StaffMember.maxPin),
        ],
        decoration: shopField(context, label, '', icon: Icons.pin_outlined)
            .copyWith(errorText: error),
      );
}
