import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/services/google_desktop.dart';
import '../../core/utils/on_web.dart';
import 'google_web_button.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pos_colors.dart';
import '../../core/widgets/ui/app_ui.dart';
import '../../core/l10n/l10n.dart';

/// "Continue with Google": white (dark grey in dark mode) with the
/// four-colour G, as Google asks sign-in buttons to look.
class GoogleButton extends StatelessWidget {
  final String? label;
  final VoidCallback? onPressed;
  final bool busy;

  const GoogleButton({
    super.key,
    this.label,
    required this.onPressed,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!busy) return _button(context, false);
    // On a computer the person signs in in the browser meanwhile.
    return ValueListenableBuilder<bool>(
      valueListenable: GoogleDesktop.waiting,
      builder: (context, waiting, _) {
        if (!waiting) return _button(context, false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _button(context, true),
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                key: const ValueKey('google-cancel'),
                onPressed: GoogleDesktop.cancel,
                child: Text(tr('Cancel'),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _button(BuildContext context, bool inBrowser) {
    final colors = PosColors.of(context);
    final enabled = onPressed != null && !busy;
    if (onWeb && enabled) return GoogleWebButton(onSignedIn: onPressed!);
    return PressScale(
      builder: (context, onHighlight) => Material(
        color: colors.isDark ? const Color(0xFF131314) : Colors.white,
        shape: StadiumBorder(
          side: BorderSide(
            color: colors.isDark
                ? const Color(0xFF8E918F)
                : const Color(0xFF747775),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('google-button'),
          onHighlightChanged: onHighlight,
          onTap: enabled ? onPressed : null,
          child: SizedBox(
            height: 52,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox.square(
                  dimension: 20,
                  child: CustomPaint(painter: _GoogleG()),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    inBrowser
                        ? tr('Finish signing in in your browser')
                        : busy
                            ? tr('Please wait…')
                            : label ?? tr('Continue with Google'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.isDark
                          ? const Color(0xFFE3E3E3)
                          : const Color(0xFF1F1F1F),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A line with "or" in the middle, between Google and the email form.
class OrDivider extends StatelessWidget {
  final String? text;
  const OrDivider({super.key, this.text});

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Row(
        children: [
          Expanded(child: Divider(color: colors.divider)),
          Flexible(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                text ?? tr('or'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: colors.textSecondary),
              ),
            ),
          ),
          Expanded(child: Divider(color: colors.divider)),
        ],
      ),
    );
  }
}

/// The Google "G", drawn as four arcs and a bar.
class _GoogleG extends CustomPainter {
  const _GoogleG();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.2;
    final rect =
        Rect.fromCircle(center: Offset(s / 2, s / 2), radius: (s - stroke) / 2);
    Paint arc(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    double deg(double d) => d * math.pi / 180;
    // Angles clockwise from 3 o'clock.
    canvas.drawArc(
        rect, deg(-40), deg(-100), false, arc(const Color(0xFFEA4335)));
    canvas.drawArc(
        rect, deg(-140), deg(-90), false, arc(const Color(0xFFFBBC05)));
    canvas.drawArc(
        rect, deg(130), deg(-85), false, arc(const Color(0xFF34A853)));
    canvas.drawArc(
        rect, deg(45), deg(-45), false, arc(const Color(0xFF4285F4)));
    canvas.drawRect(
      Rect.fromLTWH(s / 2, s / 2 - stroke / 2, s / 2 - stroke * 0.05, stroke),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
