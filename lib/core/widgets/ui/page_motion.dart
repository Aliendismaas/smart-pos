import 'package:flutter/material.dart';

import 'motion.dart';

/// How screens arrive and leave.
class PageMotion {
  static const pushDuration = Duration(milliseconds: 420);
  static const popDuration = Duration(milliseconds: 300);
  static const modalDuration = Duration(milliseconds: 460);

  /// The screen underneath steps back a little while another covers it.
  static Widget _recede(Animation<double> secondary, Widget child) {
    final t = CurvedAnimation(
      parent: secondary,
      curve: Motion.standard,
      reverseCurve: Motion.standard,
    );
    return AnimatedBuilder(
      animation: t,
      builder: (context, child) => t.value == 0
          ? child!
          : Transform.scale(scale: 1 - 0.04 * t.value, child: child),
      child: child,
    );
  }

  /// A new screen glides in from the right and fades up.
  static Widget push(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Motion.reduced(context)) return child;
    final enter = CurvedAnimation(
      parent: animation,
      curve: Motion.enter,
      reverseCurve: Motion.exit,
    );
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, 0.6, curve: Curves.easeOut),
      reverseCurve: const Interval(0.3, 1, curve: Curves.easeIn),
    );
    return _recede(
      secondaryAnimation,
      SlideTransition(
        position: Tween(begin: const Offset(0.12, 0), end: Offset.zero)
            .animate(enter),
        child: FadeTransition(opacity: fade, child: child),
      ),
    );
  }

  /// A full-screen task (cart, scanner…) rises from the bottom.
  static Widget modal(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Motion.reduced(context)) return child;
    final rise = CurvedAnimation(
      parent: animation,
      curve: Motion.enter,
      reverseCurve: Motion.exit,
    );
    return _recede(
      secondaryAnimation,
      SlideTransition(
        position:
            Tween(begin: const Offset(0, 1), end: Offset.zero).animate(rise),
        child: child,
      ),
    );
  }
}

/// [PageMotion.push] for routes made with `MaterialPageRoute` and pages
/// built by the router without a custom transition (e.g. the tab pages).
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Duration get transitionDuration => PageMotion.pushDuration;

  @override
  Duration get reverseTransitionDuration => PageMotion.popDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return PageMotion.push(
      context,
      animation,
      secondaryAnimation,
      EntranceScope(child: child),
    );
  }
}

/// Holds the bottom-bar tabs. Switching fades the old tab out and the new
/// one in (with a slight zoom); every tab keeps its state.
class FadeThroughTabs extends StatefulWidget {
  final int currentIndex;
  final List<Widget> children;

  const FadeThroughTabs({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  @override
  State<FadeThroughTabs> createState() => _FadeThroughTabsState();
}

class _FadeThroughTabsState extends State<FadeThroughTabs>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  int? _previous;

  @override
  void didUpdateWidget(FadeThroughTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _previous = oldWidget.currentIndex;
      if (Motion.reduced(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fadeOut = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.35, curve: Curves.easeIn),
    );
    final fadeIn = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.3, 1, curve: Motion.enter),
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final animating = _controller.isAnimating;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _tab(
                i,
                visible:
                    i == widget.currentIndex || (animating && i == _previous),
                opacity: i == widget.currentIndex
                    ? fadeIn.value
                    : animating && i == _previous
                        ? 1 - fadeOut.value
                        : 0,
                scale:
                    i == widget.currentIndex ? 0.97 + 0.03 * fadeIn.value : 1,
              ),
          ],
        );
      },
    );
  }

  /// Same widget structure for every tab in every state, so none of them
  /// loses its state.
  Widget _tab(int i,
      {required bool visible, required double opacity, required double scale}) {
    final current = i == widget.currentIndex;
    return Offstage(
      key: ValueKey(i),
      offstage: !visible,
      child: TickerMode(
        enabled: visible,
        child: IgnorePointer(
          ignoring: !current,
          child: Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Transform.scale(scale: scale, child: widget.children[i]),
          ),
        ),
      ),
    );
  }
}
