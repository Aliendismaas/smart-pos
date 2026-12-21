import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/ui/page_motion.dart';
import 'pos_colors.dart';

/// App-wide palette and Material theme.
///
/// Soft grey pages, white rounded cards, one indigo accent and tinted icon
/// chips. Sizes are in logical pixels and shared through [AppSpacing] and
/// [AppRadius] so every screen lines up.
class AppTheme {
  /// Clock, battery and navigation buttons drawn so they show on the page:
  /// dark on the light theme, white on the dark one.
  static SystemUiOverlayStyle systemBars({required bool dark}) =>
      (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness:
            dark ? Brightness.light : Brightness.dark,
      );

  static const String fontFamily = 'Inter';

  // Brand
  static const Color primaryColor = Color(0xFF4953CF);
  static const Color primaryDeep = Color(0xFF353CA6);
  static const Color primarySoft = Color(0xFFE8EAF9);
  static const Color secondaryColor = Color(0xFF0EA5E9);

  // Status
  static const Color successColor = Color(0xFF2FA777);
  static const Color successSoft = Color(0xFFDFF3EA);
  static const Color errorColor = Color(0xFFF0564E);
  static const Color errorSoft = Color(0xFFFCE7E6);
  static const Color warningColor = Color(0xFFE29A2D);
  static const Color warningSoft = Color(0xFFFCF0DA);
  static const Color coralColor = Color(0xFFF2765E);
  static const Color coralSoft = Color(0xFFFCEBE4);

  // Light mode
  static const Color backgroundColor = Color(0xFFF6F6F6);
  static const Color surfaceColor = Colors.white;
  static const Color borderLight = Color(0xFFECECEF);
  static const Color dividerLight = Color(0xFFE6E7EB);
  static const Color textDark = Color(0xFF1F1F23);
  static const Color textMedium = Color(0xFF6B6E78);
  static const Color textLight = Color(0xFFA3A6B1);

  // Dark mode
  static const Color darkBackgroundColor = Color(0xFF0F1015);
  static const Color darkSurfaceColor = Color(0xFF1A1C23);
  static const Color darkBorderLight = Color(0xFF2A2D37);
  static const Color darkTextDark = Color(0xFFF2F2F5);
  static const Color darkTextMedium = Color(0xFF9EA1AD);
  static const Color darkTextLight = Color(0xFF6B6F7B);
  static const Color darkPrimary = Color(0xFF8F96F2);
  static const Color darkPrimarySoft = Color(0xFF262A4D);

  static ThemeData get lightTheme => _build(Brightness.light);
  static ThemeData get darkTheme => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final background = dark ? darkBackgroundColor : backgroundColor;
    final surface = dark ? darkSurfaceColor : surfaceColor;
    final border = dark ? darkBorderLight : borderLight;
    final text = dark ? darkTextDark : textDark;
    final textSoft = dark ? darkTextMedium : textMedium;
    final hint = dark ? darkTextLight : textLight;
    final accent = dark ? darkPrimary : primaryColor;

    final base = ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: SmoothPageTransitionsBuilder(),
        TargetPlatform.iOS: SmoothPageTransitionsBuilder(),
        TargetPlatform.windows: SmoothPageTransitionsBuilder(),
        TargetPlatform.macOS: SmoothPageTransitionsBuilder(),
        TargetPlatform.linux: SmoothPageTransitionsBuilder(),
      }),
      brightness: brightness,
      fontFamily: fontFamily,
    );
    // Material spreads the letters of small text apart; Inter is drawn to be
    // read without that.
    const tight = TextStyle(letterSpacing: 0);
    final textTheme = base.textTheme
        .copyWith(
          titleSmall: tight,
          bodySmall: tight,
          labelMedium: tight,
          labelSmall: tight,
          headlineSmall: const TextStyle(
              fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.3),
          titleLarge: const TextStyle(
              fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.2),
          titleMedium:
              const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0),
          bodyLarge: const TextStyle(
              fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: 0),
          bodyMedium: const TextStyle(fontSize: 14, letterSpacing: 0),
          labelLarge: const TextStyle(
              fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0),
        )
        .apply(bodyColor: text, displayColor: text, fontFamily: fontFamily);

    final stadium = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.pill),
    );
    const buttonText = TextStyle(
      fontFamily: fontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );

    return base.copyWith(
      extensions: [dark ? PosColors.dark : PosColors.light],
      primaryColor: primaryColor,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: dark ? darkBorderLight : dividerLight,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryColor,
        brightness: brightness,
      ).copyWith(
        primary: dark ? darkPrimary : primaryColor,
        onPrimary: Colors.white,
        primaryContainer: dark ? darkPrimarySoft : primarySoft,
        onPrimaryContainer: accent,
        secondary: secondaryColor,
        surface: surface,
        onSurface: text,
        onSurfaceVariant: textSoft,
        outline: border,
        outlineVariant: border,
        error: errorColor,
      ),
      textTheme: textTheme,
      dividerTheme: DividerThemeData(
        color: dark ? darkBorderLight : dividerLight,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 4,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: text,
          fontWeight: FontWeight.w700,
          fontSize: 22,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: text),
        actionsIconTheme: IconThemeData(color: text),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: dark ? BorderSide(color: border) : BorderSide.none,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF2A2D37) : textDark,
        contentTextStyle: const TextStyle(
            fontFamily: fontFamily, color: Colors.white, fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: hint, fontWeight: FontWeight.w400),
        labelStyle: TextStyle(color: textSoft),
        floatingLabelStyle: TextStyle(color: accent),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: const BorderSide(color: errorColor, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: const BorderSide(color: errorColor, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          disabledBackgroundColor: primaryColor.withValues(alpha: 0.45),
          disabledForegroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(64, AppSize.button),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: stadium,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, AppSize.button),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: stadium,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          backgroundColor: surface,
          minimumSize: const Size(64, AppSize.button),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          side: BorderSide(color: border),
          shape: stadium,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: buttonText.copyWith(fontSize: 15),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? primaryColor
                : (dark ? darkBorderLight : const Color(0xFFE3E4E8))),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: accent,
        textColor: text,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
    );
  }
}

/// Spacing scale (logical pixels).
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;

  /// Side margin of page content.
  static const double page = 20;
}

/// Corner radius scale (logical pixels).
class AppRadius {
  static const double chip = 12;
  static const double tile = 14;
  static const double field = 16;
  static const double card = 22;
  static const double sheet = 28;
  static const double pill = 100;
}

/// Shared component sizes (logical pixels).
class AppSize {
  static const double button = 52;
  static const double iconChip = 38;
  static const double headerAction = 40;

  /// Text size of the title at the top of a page.
  static const double pageTitle = 21;
}
