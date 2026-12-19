import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';
import 'motion.dart';

/// Shows a short "done" moment over the app: a green circle with a check
/// that draws itself, a title and an optional line under it. It fades away
/// on its own and never blocks taps. [overlay] is for callers above the
/// app's screens.
void showSuccessBurst(BuildContext context,
    {required String title, String? subtitle, OverlayState? overlay}) {
  overlay ??= Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  Haptics.tap();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _SuccessBurst(
      title: title,
      subtitle: subtitle,
      onDone: () {
        if (entry.mounted) entry.remove();
      },
    ),
  );
  overlay.insert(entry);
}

class _SuccessBurst extends StatefulWidget {
  final String title;
  final String? subtitle;
  final VoidCallback onDone;

  const _SuccessBurst({
    required this.title,
    required this.subtitle,
    required this.onDone,
  });

  @override
  State<_SuccessBurst> createState() => _SuccessBurstState();
}

class _SuccessBurstState extends State<_SuccessBurst>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    final popIn = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.25, curve: Curves.easeOutBack),
    );
    final check = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.12, 0.42, curve: Curves.easeOutCubic),
    );
    final fadeOut = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.78, 1, curve: Curves.easeIn),
    );
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Opacity(
          opacity: (1 - fadeOut.value).clamp(0.0, 1.0),
          child: Center(
            child: Transform.scale(
              scale: 0.7 + 0.3 * popIn.value,
              child: Opacity(
                opacity: popIn.value.clamp(0.0, 1.0),
                child: Material(
                  color: colors.card,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                  ),
                  shadowColor: Colors.transparent,
                  child: Container(
                    width: 220,
                    padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.card),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 40,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: colors.success,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: colors.success.withValues(alpha: 0.35),
                                blurRadius: 18 * popIn.value,
                                spreadRadius: 4 * popIn.value,
                              ),
                            ],
                          ),
                          child: CustomPaint(
                            painter: _CheckPainter(check.value),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          widget.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            widget.subtitle!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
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
}

/// A white tick drawn from left to right as [progress] goes 0 → 1.
class _CheckPainter extends CustomPainter {
  final double progress;

  _CheckPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.67)
      ..lineTo(size.width * 0.73, size.height * 0.36);
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final metrics = path.computeMetrics().toList();
    final total = metrics.fold<double>(0, (s, m) => s + m.length);
    var left = total * progress;
    for (final PathMetric m in metrics) {
      if (left <= 0) break;
      canvas.drawPath(m.extractPath(0, left.clamp(0, m.length)), paint);
      left -= m.length;
    }
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress;
}
