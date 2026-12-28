import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../account/account_photo.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/utils/on_web.dart';
import '../../desktop/desktop_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/pos_colors.dart';
import '../../../core/widgets/ui/app_ui.dart';
import '../../account/owner_check.dart';
import '../../shop/presentation/bloc/shop_bloc.dart';
import '../staff.dart';
import '../../../core/l10n/l10n.dart';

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
          _message = tr('Too many wrong tries. Try again in {left} s', {'left': left});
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
            ? tr('Wrong PIN. 1 try left')
            : tr('Wrong PIN. {triesLeft} tries left', {'triesLeft': result.triesLeft});
      });
    }
  }

  Future<void> _forgot(StaffMember m) async {
    if (m.role != StaffRole.owner) {
      await showAppSheet<void>(
        context: context,
        title: tr('Forgot your PIN?'),
        subtitle: tr('Ask the owner or a manager to set a new PIN for you in '
            'Manage → Staff.'),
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
        title: tr('Reset the owner PIN'),
        subtitle: tr('The owner PIN can only be reset with the online account '
            "password, and this phone isn't signed in to an account. Ask "
            'someone who knows the PIN to sign in.'),
        builder: (sheet) => AppButton(
          label: 'OK',
          onPressed: () => Navigator.pop(sheet),
        ),
      );
      return;
    }
    final ok = await showAppSheet<bool>(
      context: context,
      title: tr('Reset the owner PIN'),
      subtitle: SyncService.hasPassword
          ? tr('Enter the password of the online account '
              '({userEmail}). Needs internet.', {'userEmail': SyncService.userEmail})
          : tr('Confirm with the Google account of the shop '
              '({userEmail}). Needs internet.', {'userEmail': SyncService.userEmail}),
      builder: (_) => const SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: OwnerCheck(
          onPassword: SyncService.verifyPassword,
          onGoogle: SyncService.verifyGoogle,
        ),
      ),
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
    if (onComputer &&
        MediaQuery.sizeOf(context).width >= DesktopFrame.minWidth) {
      return _desktop(colors, people, picked);
    }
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
          state is ShopLoaded ? state.shop.name : 'Trezora',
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
          tr("Who's working?"),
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
                StaffAvatar(member: m, size: 46),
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
      builder: (context, box) => _escBack(canSwitch, SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: 12),
              _shopName(colors),
              const SizedBox(height: 14),
              StaffAvatar(member: m, size: 64),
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
                tr('Enter your PIN'),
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
                      child: Text(tr('Not you?')),
                    ),
                  TextButton(
                    onPressed: () => _forgot(m),
                    child: Text(tr('Forgot PIN?')),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      )),
    );
  }

  /// Esc goes back to "Who's working?".
  Widget _escBack(bool canSwitch, Widget child) => canSwitch
      ? CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => _pick(null),
          },
          child: child,
        )
      : child;

  // ------------------------------------------------------------- computer

  /// On a computer: one card in the middle, the shop on a coloured side and
  /// the people or the PIN beside it, all usable from the keyboard.
  Widget _desktop(
      PosColors colors, List<StaffMember> people, StaffMember? picked) {
    final size = MediaQuery.sizeOf(context);
    final height = math.min(560.0, size.height - 48);
    return Scaffold(
      backgroundColor: colors.panel,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            key: const ValueKey('lock-desktop'),
            width: math.min(960.0, size.width - 48),
            height: math.max(height, 460),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: colors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                      alpha: colors.isDark ? 0.35 : 0.06),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: Motion.of(context, Motion.medium),
                    switchInCurve: Motion.enter,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                                begin: const Offset(0.04, 0), end: Offset.zero)
                            .animate(animation),
                        child: child,
                      ),
                    ),
                    child: picked == null
                        ? _desktopPeople(colors, people)
                        : _desktopPin(colors, picked,
                            canSwitch: people.length > 1),
                  ),
                ),
                SizedBox(width: 400, child: _brandSide(colors)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The shop's picture and name. The picture has a white background, so
  /// this side stays light in the dark look too.
  static const banner = 'assets/images/login banner image.png';

  Widget _brandSide(PosColors colors) {
    const ink = Color(0xFF1B1F3B);
    const soft = Color(0xFF5A607F);
    const indigo = Color(0xFF4953CF);
    return DecoratedBox(
      key: const ValueKey('lock-banner'),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(left: BorderSide(color: colors.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 28, 28, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0xFFE8EAFD),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(AppIcons.lock, size: 21, color: indigo),
            ),
            Expanded(
              child: Center(
                child: Image.asset(
                  banner,
                  fit: BoxFit.contain,
                  cacheWidth: 900,
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
            BlocBuilder<ShopBloc, ShopState>(
              builder: (context, state) => Text(
                state is ShopLoaded ? state.shop.name : 'Trezora',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Everyone signs in with their own PIN, so each sale shows '
                  'who made it.'),
              style: const TextStyle(fontSize: 13.5, height: 1.45, color: soft),
            ),
          ],
        ),
      ),
    );
  }

  /// A small line saying which keys to use.
  Widget _keysHint(PosColors colors, String text) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(AppIcons.keyboard, size: 15, color: colors.textMuted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted),
            ),
          ),
        ],
      );

  Widget _desktopPeople(PosColors colors, List<StaffMember> people) {
    return Padding(
      key: const ValueKey('people'),
      padding: const EdgeInsets.fromLTRB(40, 36, 40, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr("Who's working?"),
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Choose your name, then enter your PIN.'),
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          const SizedBox(height: 22),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              const gap = 12.0;
              final columns = box.maxWidth >= 390 ? 3 : 2;
              final width = (box.maxWidth - gap * (columns - 1)) / columns;
              return FocusTraversalGroup(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final (i, m) in people.indexed)
                        SizedBox(
                          width: width,
                          child: _PersonTile(
                            key: ValueKey('lock-person-${m.id}'),
                            member: m,
                            autofocus: i == 0,
                            onTap: () => _pick(m),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 12),
          _keysHint(colors, tr('Use the arrow keys and Enter to choose.')),
        ],
      ),
    );
  }

  Widget _desktopPin(PosColors colors, StaffMember m,
      {required bool canSwitch}) {
    final waiting = _session.waitUntil(m) != null;
    final link = TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: colors.accent);
    return _escBack(
      canSwitch,
      LayoutBuilder(
        key: ValueKey('pin-${m.id}'),
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight - 40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                StaffAvatar(member: m, size: 60),
                const SizedBox(height: 10),
                Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Enter your PIN'),
                  style: TextStyle(fontSize: 14, color: colors.textSecondary),
                ),
                const SizedBox(height: 18),
                PinPad(
                  key: _pad,
                  length: m.pinLength,
                  enabled: !waiting,
                  compact: true,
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
                  height: 34,
                  child: Center(
                    child: Text(
                      _message ?? '',
                      key: ValueKey(_message),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: _error ? colors.danger : colors.textSecondary,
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
                        child: Text(tr('Not you?'), style: link),
                      ),
                    TextButton(
                      onPressed: () => _forgot(m),
                      child: Text(tr('Forgot PIN?'), style: link),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _keysHint(
                    colors,
                    canSwitch
                        ? tr('Type your PIN on the keyboard. Esc goes back.')
                        : tr('Type your PIN on the keyboard.')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One person on the computer's "Who's working?": a tile that the arrow
/// keys move between and Enter opens.
class _PersonTile extends StatefulWidget {
  final StaffMember member;
  final bool autofocus;
  final VoidCallback onTap;

  const _PersonTile({
    super.key,
    required this.member,
    required this.autofocus,
    required this.onTap,
  });

  @override
  State<_PersonTile> createState() => _PersonTileState();
}

class _PersonTileState extends State<_PersonTile> {
  bool _focused = false;
  bool _hover = false;
  final _focus = FocusNode(debugLabel: 'person');

  @override
  void initState() {
    super.initState();
    // The PIN pad fading out still holds focus, so plain autofocus would
    // be skipped.
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final m = widget.member;
    final lit = _focused || _hover;
    return AnimatedContainer(
      duration: Motion.of(context, Motion.fast),
      decoration: BoxDecoration(
        color: lit ? colors.accentSoft : colors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _focused ? colors.accent : colors.border,
          width: _focused ? 2 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          focusNode: _focus,
          onTap: widget.onTap,
          onFocusChange: (v) => setState(() => _focused = v),
          onHover: (v) => setState(() => _hover = v),
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
            child: Column(
              children: [
                StaffAvatar(member: m, size: 52),
                const SizedBox(height: 10),
                Text(
                  m.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  m.role.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
            ),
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

  /// Smaller keys, for a computer.
  final bool compact;

  const PinPad({
    super.key,
    required this.length,
    required this.onCompleted,
    this.enabled = true,
    this.onChanged,
    this.compact = false,
  });

  @override
  State<PinPad> createState() => PinPadState();
}

class PinPadState extends State<PinPad> with SingleTickerProviderStateMixin {
  String _pin = '';
  late final _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420));
  final _focus = FocusNode(debugLabel: 'PIN pad');

  @override
  void initState() {
    super.initState();
    // Take the keyboard, also from the person picked a moment ago (still
    // fading out, and still holding focus).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _shake.dispose();
    _focus.dispose();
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

  static final _digits = {
    for (var d = 0; d <= 9; d++) ...{
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + d): '$d',
      LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + d): '$d',
    },
  };

  /// Numbers and Backspace from a keyboard.
  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final digit = _digits[event.logicalKey];
    if (digit != null) {
      if (event is KeyDownEvent) _press(digit);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final compact = widget.compact;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Column(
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
            label: tr('{count} of {count2} digits entered', {'count': _pin.length, 'count2': widget.length}),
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
        SizedBox(height: compact ? 20 : 24),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: compact ? 264 : 300),
          child: Column(
            children: [
              for (final row in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
              ])
                Row(
                  children: [
                    for (final d in row) _digitKey(colors, d),
                  ],
                ),
              Row(
                children: [
                  const Expanded(child: SizedBox()),
                  _digitKey(colors, '0'),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(compact ? 5 : 6),
                      child: AspectRatio(
                        aspectRatio: compact ? 1.6 : 1.35,
                        child: IconButton(
                          tooltip: tr('Delete'),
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
      ),
    );
  }

  Widget _digitKey(PosColors colors, String digit) => Expanded(
        child: Padding(
          padding: EdgeInsets.all(widget.compact ? 5 : 6),
          child: AspectRatio(
            aspectRatio: widget.compact ? 1.6 : 1.35,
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
                  // Typing goes to the pad, not to each key.
                  canRequestFocus: false,
                  onHighlightChanged: onHighlight,
                  onTap: widget.enabled ? () => _press(digit) : null,
                  child: Center(
                    child: Text(
                      digit,
                      style: TextStyle(
                        fontSize: widget.compact ? 21 : 24,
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
