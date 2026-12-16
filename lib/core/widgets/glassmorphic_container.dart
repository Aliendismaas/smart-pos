import 'dart:ui';
import 'package:flutter/material.dart';

class GlassmorphicContainer extends StatelessWidget {
  final Widget child;
  final double blur;
  final double opacity;
  final Color color;
  final BorderRadius borderRadius;
  final double borderWidth;
  final Color borderColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final List<BoxShadow>? boxShadow;

  const GlassmorphicContainer({
    super.key,
    required this.child,
    this.blur = 15.0,
    this.opacity = 0.12,
    this.color = Colors.white,
    this.borderRadius = const BorderRadius.all(Radius.circular(16.0)),
    this.borderWidth = 1.2,
    this.borderColor = Colors.white,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.boxShadow,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Resolve dynamic colors for dark/light themes dynamically
    Color resolvedBgColor = color;
    double resolvedOpacity = opacity;
    if (color == Colors.white) {
      resolvedBgColor = isDark ? const Color(0xFF151B26) : Colors.white;
      resolvedOpacity = isDark ? 0.45 : opacity;
    }

    Color resolvedBorderColor = borderColor;
    if (borderColor == Colors.white) {
      resolvedBorderColor = isDark ? const Color(0xFF242F41) : Colors.white;
    } else if (borderColor == const Color(0xFFE2E8F0)) {
      resolvedBorderColor = isDark ? const Color(0xFF242F41) : const Color(0xFFE2E8F0);
    }

    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadow ??
            [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.03),
                blurRadius: 24,
                spreadRadius: 2,
                offset: const Offset(0, 8),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: resolvedBgColor.withValues(alpha: resolvedOpacity),
              borderRadius: borderRadius,
              border: Border.all(
                color: resolvedBorderColor.withValues(
                    alpha: resolvedOpacity * (isDark ? 1.2 : 2.0)),
                width: borderWidth,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
