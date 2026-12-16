import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/google_auth.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../account/google_button.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../staff.dart';

/// "Who's working?" then a PIN pad. Route: /lock (`?from=` is where to go
/// after unlocking).
class LockPage extends StatefulWidget {
  const LockPage({super.key});

  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  final _pad = GlobalKey<PinPadState>();
  StaffMember? _picked;
  String? _message;
  bool _error = false;
  Timer? _tick;

  StaffSession get _session => StaffSession.instance;

  @override
  void initState() {
    super.initState();
    final people = _session.activeMembers;
    if (people.length == 1) _picked = people.single;
    _startCountdownIfWaiting();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _pick(StaffMember? m) {
    Haptics.select();
    _tick?.cancel();
    setState(() {
      _picked = m;
      _message = null;
      _error = false;
    });
    _startCountdownIfWaiting();
  }

  void _startCountdownIfWaiting() {
    final m = _picked;
    if (m == null) return;
    final until = _session.waitUntil(m);
    if (until == null) return;
    void update() {
      final left =
          (until.difference(_session.now()).inMilliseconds / 1000).ceil();
      if (left <= 0 || _session.waitUntil(m) == null) {
        _tick?.cancel();
        setState(() {
          _message = null;
          _error = false;
        });
      } else {
        setState(() {
          _error = true;
          _message = 'Too many wrong tries. Try again in $left s';
        });
      }
    }

    update();
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => update());
  }

  void _submit(String pin) {
    final m = _picked!;
    final result = _session.unlock(m, pin);
    if (result.ok) {
      Haptics.tap();
      return; // The router leaves this page.
    }
    HapticFeedback.heavyImpact();
    _pad.currentState?.shake();
    if (result.waitUntil != null) {
      _startCountdownIfWaiting();
    } else {
      setState(() {
        _error = true;
        _message = result.triesLeft == 1
            ? 'Wrong PIN. 1 try left'
            : 'Wrong PIN. ${result.triesLeft} tries left';
      });
    }
  }

  Future<void> _forgot(StaffMember m) async {
    if (m.role != StaffRole.owner) {
      await showAppSheet<void>(
        context: context,
        title: 'Forgot your PIN?',
        subtitle: 'Ask the owner or a manager to set a new PIN for you in '
            'Manage → Staff.',
        builder: (sheet) => AppButton(
          label: 'OK',
          onPressed: () => Navigator.pop(sheet),
        ),
      );
      return;
    }
    if (!SyncService.isConnected) {
      await showAppSheet<void>(
        context: context,
        title: 'Reset the owner PIN',
        subtitle: 'The owner PIN can only be reset with the online account '
            "password, and this phone isn't signed in to an account. Ask "
            'someone who knows the PIN to sign in.',
        builder: (sheet) => AppButton(
          label: 'OK',
          onPressed: () => Navigator.pop(sheet),
        ),
      );
      return;
    }
    final ok = await showAppSheet<bool>(
      context: context,
      title: 'Reset the owner PIN',
      subtitle: SyncService.hasPassword
          ? 'Enter the password of the online account '
              '(${SyncService.userEmail}). Needs internet.'
          : 'Confirm with the Google account of the shop '
              '(${SyncService.userEmail}). Needs internet.',
      builder: (_) => const _PasswordCheck(),
    );
    if (ok != true || !mounted) return;
    _session.signInAs(m);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    context.go('/staff/edit/${m.id}?reset=1');
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final people = _session.activeMembers;
    final picked = _picked;
    return Scaffold(
      backgroundColor: colors.panel,
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: Motion.of(context, Motion.medium),
          switchInCurve: Motion.enter,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0.06, 0), end: Offset.zero)
                  .animate(animation),
              child: child,
            ),
          ),
          child: picked == null
              ? _people(colors, people)
              : _pin(colors, picked, canSwitch: people.length > 1),
        ),
      ),
    );
  }

  Widget _shopName(PosColors colors) => BlocBuilder<ShopBloc, ShopState>(
        builder: (context, state) => Text(
          state is ShopLoaded ? state.shop.name : 'Smart POS',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
      );

  Widget _people(PosColors colors, List<StaffMember> people) {
    return ListView(
      key: const ValueKey('people'),
      padding:
          const EdgeInsets.fromLTRB(AppSpacing.page, 32, AppSpacing.page, 24),
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.lock_outline_rounded,
                size: 32, color: colors.accent),
          ),
        ),
        const SizedBox(height: 16),
        _shopName(colors),
        const SizedBox(height: 4),
        Text(
          "Who's working?",
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 24),
        for (final m in people) ...[
          SectionCard(
            onTap: () => _pick(m),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                LetterAvatar(text: m.name, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        m.role.label,
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.textMuted),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _pin(PosColors colors, StaffMember m, {required bool canSwitch}) {
    final waiting = _session.waitUntil(m) != null;
    return LayoutBuilder(
      key: ValueKey('pin-${m.id}'),
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: 12),
              _shopName(colors),
              const SizedBox(height: 14),
              LetterAvatar(text: m.name, size: 64),
              const SizedBox(height: 10),
              Text(
                m.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Enter your PIN',
                style: TextStyle(fontSize: 15, color: colors.textSecondary),
              ),
              const SizedBox(height: 20),
              PinPad(
                key: _pad,
                length: m.pinLength,
                enabled: !waiting,
                onCompleted: _submit,
                onChanged: () {
                  if (_error && !waiting) {
                    setState(() {
                      _error = false;
                      _message = null;
                    });
                  }
                },
              ),
              SizedBox(
                height: 40,
                child: Center(
                  child: AnimatedSwitcher(
                    duration: Motion.of(context, Motion.fast),
                    child: Text(
                      _message ?? '',
                      key: ValueKey(_message),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _error ? colors.danger : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  if (canSwitch)
                    TextButton(
                      onPressed: () => _pick(null),
                      child: const Text('Not you?'),
                    ),
                  TextButton(
                    onPressed: () => _forgot(m),
                    child: const Text('Forgot PIN?'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dots for the digits typed so far and a number pad. Calls [onCompleted]
/// once [length] digits are in, then clears.
class PinPad extends StatefulWidget {
  final int length;
  final bool enabled;
  final ValueChanged<String> onCompleted;
  final VoidCallback? onChanged;

  const PinPad({
    super.key,
    required this.length,
    required this.onCompleted,
    this.enabled = true,
    this.onChanged,
  });

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _pin = '';
  late final _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  /// Wrong PIN: the dots shake and clear.
  void shake() {
    setState(() => _pin = '');
    if (!Motion.reduced(context)) _shake.forward(from: 0);
  }

  void _press(String digit) {
    if (!widget.enabled || _pin.length >= widget.length) return;
    Haptics.select();
    setState(() => _pin += digit);
    widget.onChanged?.call();
    if (_pin.length == widget.length) {
      final pin = _pin;
      setState(() => _pin = '');
      widget.onCompleted(pin);
    }
  }

  void _back() {
    if (_pin.isEmpty) return;
    Haptics.select();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Column(
      children: [
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) => Transform.translate(
            offset: Offset(
                math.sin(_shake.value * math.pi * 6) * 12 * (1 - _shake.value),
                0),
            child: child,
          ),
          child: Semantics(
            label: '${_pin.length} of ${widget.length} digits entered',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.length; i++)
                  AnimatedContainer(
                    duration: Motion.of(context, Motion.fast),
                    curve: Curves.easeOutBack,
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: i < _pin.length ? 18 : 14,
                    height: i < _pin.length ? 18 : 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color:
                          i < _pin.length ? colors.accent : Colors.transparent,
                      border: Border.all(
                        color:
                            i < _pin.length ? colors.accent : colors.textMuted,
                        width: 2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Column(
            children: [
              for (final row in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
              ])
                Row(
                  children: [
                    for (final d in row) _key(colors, d),
                  ],
                ),
              Row(
                children: [
                  const Expanded(child: SizedBox()),
                  _key(colors, '0'),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: AspectRatio(
                        aspectRatio: 1.35,
                        child: IconButton(
                          tooltip: 'Delete',
                          onPressed: _back,
                          icon: Icon(Icons.backspace_outlined,
                              color: colors.textSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _key(PosColors colors, String digit) => Expanded(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AspectRatio(
            aspectRatio: 1.35,
            child: PressScale(
              scale: 0.92,
              builder: (context, onHighlight) => Material(
                color: colors.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.field),
                  side: colors.isDark
                      ? BorderSide(color: colors.border)
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey('pin-key-$digit'),
                  onHighlightChanged: onHighlight,
                  onTap: widget.enabled ? () => _press(digit) : null,
                  child: Center(
                    child: Text(
                      digit,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: widget.enabled
                            ? colors.textPrimary
                            : colors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Checks the online account password; pops true when it's right.
class _PasswordCheck extends StatefulWidget {
  const _PasswordCheck();

  @override
  State<_PasswordCheck> createState() => _PasswordCheckState();
}

class _PasswordCheckState extends State<_PasswordCheck> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await SyncService.verifyPassword(_password.text);
    if (!mounted) return;
    _done(result);
  }

  Future<void> _checkGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? idToken;
    try {
      idToken = await GoogleAuth.getIdToken();
    } on GoogleAuthError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (!mounted) return;
    if (idToken == null) {
      setState(() => _busy = false);
      return;
    }
    final result = await SyncService.verifyGoogle(idToken);
    if (!mounted) return;
    _done(result);
  }

  void _done(SyncResult result) {
    if (result.success) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final password = SyncService.hasPassword;
    final google = SyncService.usesGoogle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (google) ...[
          GoogleButton(
            label: 'Confirm with Google',
            busy: _busy && _password.text.isEmpty,
            onPressed: _busy ? null : _checkGoogle,
          ),
          if (!password && _error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: PosColors.of(context).danger,
                ),
              ),
            ),
          if (password) const OrDivider(text: 'or use the password'),
        ],
        if (password) ...[
          TextField(
            key: const ValueKey('reset-password'),
            controller: _password,
            obscureText: true,
            autofocus: !google,
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: 'Account password',
              errorText: _error,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label:
                _busy && _password.text.isNotEmpty ? 'Checking…' : 'Continue',
            onPressed: _busy || _password.text.isEmpty ? null : _check,
          ),
        ],
      ],
    );
  }
}
