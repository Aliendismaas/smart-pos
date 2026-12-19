import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../utils/qty.dart';

/// Shared timings and curves, so every screen moves the same way.
class Motion {
  static const fast = Duration(milliseconds: 140);
  static const medium = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);

  /// Starts quickly and settles gently; for things arriving on screen.
  static const enter = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Speeds up as it goes; for things leaving.
  static const exit = Cubic(0.3, 0.0, 0.8, 0.15);

  /// For things changing in place.
  static const standard = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Bottom sheets rise a little slower than the default and settle softly.
  static const sheet = AnimationStyle(
    duration: Duration(milliseconds: 380),
    reverseDuration: Duration(milliseconds: 240),
    curve: enter,
    reverseCurve: exit,
  );

  /// True when the phone asks for less motion (accessibility setting).
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [d], or zero when motion is reduced.
  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

/// Light taps from the phone's vibration motor on key actions.
class Haptics {
  static void tap() => HapticFeedback.lightImpact();
  static void select() => HapticFeedback.selectionClick();
}

/// Shrinks its child a little while pressed and springs back on release.
///
/// [builder] gets a callback to pass to `InkWell.onHighlightChanged`, so
/// the press follows the ink exactly (a scroll cancels it).
class PressScale extends StatefulWidget {
  final Widget Function(BuildContext context, ValueChanged<bool> onHighlight)
      builder;

  /// Scale while pressed.
  final double scale;
  final bool enabled;

  const PressScale({
    super.key,
    required this.builder,
    this.scale = 0.96,
    this.enabled = true,
  });

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _pressed = false;

  void _onHighlight(bool value) {
    if (!widget.enabled || value == _pressed || !mounted) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    // MetaData keeps this widget itself on the hit-test path (a transform
    // alone isn't), so taps found by widget still land on it.
    return MetaData(
      behavior: HitTestBehavior.deferToChild,
      child: AnimatedScale(
        scale: _pressed && !reduced ? widget.scale : 1,
        duration: _pressed ? const Duration(milliseconds: 90) : Motion.medium,
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.builder(context, _onHighlight),
      ),
    );
  }
}

/// Lets the cards of a newly shown screen arrive one after another.
///
/// Each [FadeSlideIn] below takes the next place in line while the screen
/// is new; anything built later (scrolling, rebuilds) just appears.
class EntranceScope extends StatefulWidget {
  final Widget child;

  const EntranceScope({super.key, required this.child});

  /// How long after the screen appears new items still animate in.
  static const window = Duration(milliseconds: 550);

  static _EntranceScopeState? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_EntranceMarker>()?.state;

  @override
  State<EntranceScope> createState() => _EntranceScopeState();
}

class _EntranceScopeState extends State<EntranceScope> {
  final _started = Stopwatch()..start();
  int _next = 0;

  /// The next place in line, or null once the screen isn't new any more.
  int? claim() {
    if (_started.elapsed > EntranceScope.window) return null;
    return _next++;
  }

  @override
  Widget build(BuildContext context) =>
      _EntranceMarker(state: this, child: widget.child);
}

class _EntranceMarker extends InheritedWidget {
  final _EntranceScopeState state;

  const _EntranceMarker({required this.state, required super.child});

  @override
  bool updateShouldNotify(_EntranceMarker oldWidget) => false;
}

/// Fades and slides its child up into place when a screen opens. Outside
/// an [EntranceScope] (or once the screen has settled) it shows the child
/// as is.
class FadeSlideIn extends StatefulWidget {
  final Widget child;

  /// How far below its place the child starts.
  final double offset;

  const FadeSlideIn({super.key, required this.child, this.offset = 14});

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  static const _step = Duration(milliseconds: 45);
  static const _maxSteps = 8;
  static const _duration = Duration(milliseconds: 460);

  AnimationController? _controller;
  Animation<double>? _progress;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null || _progress != null) return;
    final order =
        Motion.reduced(context) ? null : EntranceScope._of(context)?.claim();
    if (order == null) {
      _progress = const AlwaysStoppedAnimation(1);
      return;
    }
    final delay = _step * (order < _maxSteps ? order : _maxSteps);
    final total = delay + _duration;
    final controller = AnimationController(vsync: this, duration: total);
    _controller = controller;
    _progress = CurvedAnimation(
      parent: controller,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: Motion.enter,
      ),
    );
    controller.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress!;
    if (_controller == null) return widget.child;
    return AnimatedBuilder(
      animation: progress,
      builder: (context, child) => Opacity(
        opacity: progress.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - progress.value) * widget.offset),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// A number that counts to its value when it appears and glides to each
/// new value, e.g. a sales total.
class AnimatedAmount extends StatefulWidget {
  final double value;
  final String Function(double value) format;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;

  /// Counts up from zero the first time it's shown.
  final bool countUp;

  const AnimatedAmount({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.textAlign,
    this.maxLines = 1,
    this.countUp = true,
  });

  @override
  State<AnimatedAmount> createState() => _AnimatedAmountState();
}

class _AnimatedAmountState extends State<AnimatedAmount> {
  late double _from = widget.countUp ? 0 : widget.value;

  @override
  void didUpdateWidget(AnimatedAmount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _from = oldWidget.value;
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _from, end: widget.value),
      duration: Motion.of(context, const Duration(milliseconds: 750)),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        // Land exactly on the value, whatever rounding the tween does.
        widget.format(v == widget.value ? widget.value : v),
        style: widget.style,
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
      ),
    );
  }
}

/// Cross-fades (with a small lift) whenever [child]'s key changes, e.g. a
/// value or an icon that flips.
class SwapIn extends StatelessWidget {
  final Widget child;
  final Alignment alignment;

  const SwapIn({
    super.key,
    required this.child,
    this.alignment = Alignment.centerLeft,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.medium),
      switchInCurve: Motion.enter,
      switchOutCurve: Motion.exit,
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.25), end: Offset.zero)
              .animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A whole number that rolls up when it grows and down when it shrinks,
/// like a counter (cart quantities).
class RollingCount extends StatefulWidget {
  /// Whole or decimal (1.5); shown without trailing zeros.
  final num value;
  final TextStyle? style;

  const RollingCount({super.key, required this.value, this.style});

  @override
  State<RollingCount> createState() => _RollingCountState();
}

class _RollingCountState extends State<RollingCount> {
  bool _up = true;

  @override
  void didUpdateWidget(RollingCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _up = widget.value > oldWidget.value;
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.medium),
        switchInCurve: Motion.enter,
        switchOutCurve: Motion.exit,
        transitionBuilder: (child, animation) {
          final incoming = child.key == ValueKey(widget.value);
          final from = Offset(0, (incoming == _up) ? 0.9 : -0.9);
          return SlideTransition(
            position: Tween(begin: from, end: Offset.zero).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          );
        },
        child: Text(
          formatQty(widget.value),
          key: ValueKey(widget.value),
          textAlign: TextAlign.center,
          style: widget.style,
        ),
      ),
    );
  }
}

/// Shows [child] by smoothly opening up the space for it and fading it in.
/// Hiding closes the space straight away (the child is gone at once, so
/// its controllers can be disposed safely).
class Reveal extends StatelessWidget {
  final bool visible;
  final Widget child;

  const Reveal({super.key, required this.visible, required this.child});

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.medium);
    return AnimatedSize(
      duration: duration,
      curve: Motion.standard,
      alignment: Alignment.topCenter,
      child: visible
          ? TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: duration,
              curve: Curves.easeOut,
              builder: (context, t, child) => Opacity(opacity: t, child: child),
              child: child,
            )
          : const SizedBox(width: double.infinity),
    );
  }
}
