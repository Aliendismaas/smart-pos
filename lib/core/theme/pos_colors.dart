import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Resolved colours for the current brightness, so widgets don't repeat
/// `isDark ? … : …` everywhere.
///
/// A theme extension, so switching between light and dark blends every
/// colour smoothly instead of snapping halfway through.
class PosColors extends ThemeExtension<PosColors> {
  final bool isDark;

  /// Page background.
  final Color panel;

  /// Card / sheet surface.
  final Color card;
  final Color border;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  /// Background of steppers, search fields inside sheets and pill tracks.
  final Color stepperBg;

  /// Indigo used for text, icons and selected states.
  final Color accent;

  /// Indigo tint behind icon chips and tonal buttons.
  final Color accentSoft;

  final Color success;
  final Color successSoft;
  final Color danger;
  final Color dangerSoft;
  final Color warning;
  final Color warningSoft;
  final Color coral;
  final Color coralSoft;

  /// Shadow under floating surfaces (bottom bar, sheets).
  final Color shadow;

  const PosColors._({
    required this.isDark,
    required this.panel,
    required this.card,
    required this.border,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.stepperBg,
    required this.accent,
    required this.accentSoft,
    required this.success,
    required this.successSoft,
    required this.danger,
    required this.dangerSoft,
    required this.warning,
    required this.warningSoft,
    required this.coral,
    required this.coralSoft,
    required this.shadow,
  });

  static const light = PosColors._(
    isDark: false,
    panel: AppTheme.backgroundColor,
    card: AppTheme.surfaceColor,
    border: AppTheme.borderLight,
    divider: AppTheme.dividerLight,
    textPrimary: AppTheme.textDark,
    textSecondary: AppTheme.textMedium,
    textMuted: AppTheme.textLight,
    stepperBg: Color(0xFFF3F3F6),
    accent: AppTheme.primaryColor,
    accentSoft: AppTheme.primarySoft,
    success: AppTheme.successColor,
    successSoft: AppTheme.successSoft,
    danger: AppTheme.errorColor,
    dangerSoft: AppTheme.errorSoft,
    warning: AppTheme.warningColor,
    warningSoft: AppTheme.warningSoft,
    coral: AppTheme.coralColor,
    coralSoft: AppTheme.coralSoft,
    shadow: Color(0x1F3B3F8F),
  );

  static const dark = PosColors._(
    isDark: true,
    panel: AppTheme.darkBackgroundColor,
    card: AppTheme.darkSurfaceColor,
    border: AppTheme.darkBorderLight,
    divider: AppTheme.darkBorderLight,
    textPrimary: AppTheme.darkTextDark,
    textSecondary: AppTheme.darkTextMedium,
    textMuted: AppTheme.darkTextLight,
    stepperBg: Color(0xFF23262F),
    accent: AppTheme.darkPrimary,
    accentSoft: AppTheme.darkPrimarySoft,
    success: Color(0xFF4CC495),
    successSoft: Color(0xFF173A2C),
    danger: Color(0xFFFF7A73),
    dangerSoft: Color(0xFF43201F),
    warning: Color(0xFFF2B451),
    warningSoft: Color(0xFF3D2F17),
    coral: Color(0xFFFF8C74),
    coralSoft: Color(0xFF412720),
    shadow: Color(0x66000000),
  );

  factory PosColors.of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<PosColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  PosColors copyWith() => this;

  @override
  PosColors lerp(PosColors? other, double t) {
    if (other == null || identical(this, other)) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return PosColors._(
      isDark: t < 0.5 ? isDark : other.isDark,
      panel: c(panel, other.panel),
      card: c(card, other.card),
      border: c(border, other.border),
      divider: c(divider, other.divider),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textMuted: c(textMuted, other.textMuted),
      stepperBg: c(stepperBg, other.stepperBg),
      accent: c(accent, other.accent),
      accentSoft: c(accentSoft, other.accentSoft),
      success: c(success, other.success),
      successSoft: c(successSoft, other.successSoft),
      danger: c(danger, other.danger),
      dangerSoft: c(dangerSoft, other.dangerSoft),
      warning: c(warning, other.warning),
      warningSoft: c(warningSoft, other.warningSoft),
      coral: c(coral, other.coral),
      coralSoft: c(coralSoft, other.coralSoft),
      shadow: c(shadow, other.shadow),
    );
  }
}
