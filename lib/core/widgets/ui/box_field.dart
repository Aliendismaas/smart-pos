import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/pos_colors.dart';

/// Look of a form field: a rounded outline with the label inside, above the
/// value.
InputDecoration boxFieldDecoration(
  PosColors colors, {
  String? label,
  String? hint,
  String? prefix,
  String? suffix,
  Widget? suffixIcon,

  /// Size of the prefix, e.g. smaller than a large price beside it.
  double prefixSize = 16,
}) {
  _BoxBorder border(Color color) => _BoxBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: color, width: 1.2),
      );
  return InputDecoration(
    labelText: label,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    // A floating label is drawn at three quarters of this size.
    floatingLabelStyle: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
    ),
    hintText: hint,
    hintMaxLines: 1,
    hintStyle: TextStyle(color: colors.textMuted),
    prefixText: prefix,
    prefixStyle: TextStyle(
      fontSize: prefixSize,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
    ),
    suffixText: suffix,
    suffixStyle: TextStyle(fontSize: 14, color: colors.textSecondary),
    suffixIcon: suffixIcon,
    errorMaxLines: 2,
    filled: true,
    fillColor: colors.card,
    contentPadding: label == null
        ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14)
        : const EdgeInsets.fromLTRB(14, 10, 12, 10),
    border: border(colors.border),
    enabledBorder: border(colors.border),
    focusedBorder: border(colors.accent),
    errorBorder: border(colors.danger),
    focusedErrorBorder: border(colors.danger),
  );
}

/// An outline that keeps the label inside the box instead of cutting a gap
/// in the line for it.
class _BoxBorder extends OutlineInputBorder {
  const _BoxBorder({super.borderSide, super.borderRadius});

  @override
  bool get isOutline => false;

  @override
  _BoxBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) =>
      _BoxBorder(
        borderSide: borderSide ?? this.borderSide,
        borderRadius: borderRadius ?? this.borderRadius,
      );

  @override
  _BoxBorder scale(double t) => _BoxBorder(
        borderSide: borderSide.scale(t),
        borderRadius: borderRadius * t,
      );

  static _BoxBorder _mix(OutlineInputBorder a, OutlineInputBorder b, double t) =>
      _BoxBorder(
        borderSide: BorderSide.lerp(a.borderSide, b.borderSide, t),
        borderRadius: BorderRadius.lerp(a.borderRadius, b.borderRadius, t)!,
      );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      a is OutlineInputBorder ? _mix(a, this, t) : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is OutlineInputBorder ? _mix(this, b, t) : super.lerpTo(b, t);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) =>
      super.paint(canvas, rect, textDirection: textDirection);
}
