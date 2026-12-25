import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../data/hive_database.dart';
import '../theme/app_theme.dart';
import '../theme/pos_colors.dart';
import 'ui/motion.dart';
import '../../core/l10n/l10n.dart';

/// Wraps the whole app so a theme change can spread out in a circle from
/// where the user tapped, like ink, instead of flashing.
class ThemeReveal extends StatefulWidget {
  final Widget child;

  const ThemeReveal({super.key, required this.child});

  /// Runs [change] (which switches the theme) behind a circular reveal
  /// starting at [origin]. Without a [ThemeReveal] above, or when motion is
  /// reduced, it just runs [change]; the colours still blend.
  static Future<void> run(
    BuildContext context, {
    required Offset? origin,
    required Future<void> Function() change,
  }) async {
    final state = context.findAncestorStateOfType<_ThemeRevealState>();
    if (state == null || origin == null || Motion.reduced(context)) {
      await change();
      return;
    }
    await state._reveal(origin, change);
  }

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _controller;
  ui.Image? _snapshot;
  Offset _origin = Offset.zero;

  @override
  void initState() {
    super.initState();
    // Made now, not at first use: that could be in dispose, when the whole
    // app is taken down to switch business, which is too late.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  Future<void> _reveal(Offset origin, Future<void> Function() change) async {
    if (_snapshot != null) {
      await change();
      return;
    }
    ui.Image? image;
    try {
      final boundary = _boundary.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      image = await boundary
          ?.toImage(pixelRatio: View.of(context).devicePixelRatio)
          .timeout(const Duration(milliseconds: 400));
    } catch (_) {
      image = null;
    }
    if (image == null || !mounted) {
      image?.dispose();
      await change();
      return;
    }
    setState(() {
      _snapshot = image;
      _origin = origin;
    });
    _controller.value = 0;
    await change();
    await _controller.animateTo(1, curve: Curves.easeInOutCubic);
    if (!mounted) return;
    setState(() => _snapshot = null);
    image.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (snapshot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => ClipPath(
                  clipper: _HoleClipper(_origin, _controller.value),
                  child: child,
                ),
                child: RawImage(image: snapshot, fit: BoxFit.fill),
              ),
            ),
          ),
      ],
    );
  }
}

/// Everything except a circle around [origin] that grows to cover the
/// screen as [t] goes from 0 to 1.
class _HoleClipper extends CustomClipper<Path> {
  final Offset origin;
  final double t;

  _HoleClipper(this.origin, this.t);

  @override
  Path getClip(Size size) {
    final far = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((c) => (c - origin).distance).reduce(math.max);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: far * t));
  }

  @override
  bool shouldReclip(_HoleClipper old) => old.t != t || old.origin != origin;
}

/// Settings key: the look follows the computer's light or dark setting.
const themeSystemKey = 'theme_system';

/// Saves the theme choice with the reveal starting from [origin].
Future<void> setDarkMode(BuildContext context, bool dark, {Offset? origin}) {
  Haptics.tap();
  return ThemeReveal.run(
    context,
    origin: origin,
    change: () => HiveDatabase.settingsBox.put('dark_mode', dark),
  );
}

/// The centre of [context]'s widget on screen, for [setDarkMode].
Offset? centreOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// Sun/moon switch: the knob slides across and turns from sun to moon.
class ThemeToggle extends StatelessWidget {
  final bool dark;
  final VoidCallback? onTap;

  const ThemeToggle({super.key, required this.dark, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final duration = Motion.of(context, const Duration(milliseconds: 420));
    return Semantics(
      toggled: dark,
      label: tr('Dark theme'),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: duration,
          curve: Motion.standard,
          width: 58,
          height: 32,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            gradient: LinearGradient(
              colors: dark
                  ? const [Color(0xFF1E2250), Color(0xFF3A3F8F)]
                  : const [Color(0xFFFFD27A), Color(0xFFFFB347)],
            ),
            border: Border.all(color: colors.border.withValues(alpha: 0.6)),
          ),
          child: AnimatedAlign(
            duration: duration,
            curve: Curves.easeOutBack,
            alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: AnimatedSwitcher(
                duration: duration,
                transitionBuilder: (child, animation) => RotationTransition(
                  turns: Tween(begin: 0.5, end: 1.0).animate(animation),
                  child: ScaleTransition(scale: animation, child: child),
                ),
                child: Icon(
                  dark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                  key: ValueKey(dark),
                  size: 16,
                  color:
                      dark ? const Color(0xFF3A3F8F) : const Color(0xFFF59E0B),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
