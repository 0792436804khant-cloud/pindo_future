import 'package:flutter/material.dart';

class AppTheme {
  static const Color primaryColor = Color(0xFF1E3A8A); // Deep Royal Blue
  static const Color secondaryColor = Color(0xFF0D9488); // Teal
  static const Color accentColor = Color(0xFFF59E0B); // Amber
  static const Color surfaceColor = Color(0xFFF8FAFC);
  static const Color darkBackground = Color(0xFF0F172A);

  /// Bundled Arabic font. Without it the web app draws Arabic as empty boxes until the
  /// browser has downloaded a font. A [TextStyle] that replaces the theme's style instead of
  /// merging with it (a button's `textStyle`, a `TextPainter`) must list it explicitly.
  static const List<String> arabicFontFallback = ['NotoSansArabic'];

  /// Backgrounds of the dark screens (dashboards, live class, schools), from darkest to lightest.
  static const Color darkScaffold = Color(0xFF070B14);
  static const Color darkPanel = Color(0xFF111827);
  static const Color darkRaised = Color(0xFF1E293B);

  /// The app's base theme. Almost every screen is drawn dark, so Flutter's own parts (chips,
  /// menus, dialogs, date and time pickers, text buttons) must be dark too: on the light theme
  /// they came out white with white text, or navy text on a dark page.
  static ThemeData get darkTheme {
    final scheme = ColorScheme.fromSeed(
      seedColor: primaryColor,
      brightness: Brightness.dark,
      secondary: const Color(0xFF2DD4BF),
      surface: darkPanel,
    );
    const chipLabel = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w600,
      fontFamilyFallback: arabicFontFallback,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamilyFallback: arabicFontFallback,
      colorScheme: scheme,
      scaffoldBackgroundColor: darkScaffold,
      canvasColor: darkPanel,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkPanel,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        color: darkRaised,
        elevation: 1.5,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      // Chips keep a dark, see-through fill with white text unless a screen asks otherwise.
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.08),
        selectedColor: scheme.secondary.withValues(alpha: 0.28),
        disabledColor: Colors.white.withValues(alpha: 0.04),
        labelStyle: chipLabel,
        secondaryLabelStyle: chipLabel,
        checkmarkColor: Colors.white,
        deleteIconColor: Colors.white70,
        iconTheme: const IconThemeData(color: Colors.white70, size: 18),
        side: const BorderSide(color: Colors.white24),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: darkPanel, surfaceTintColor: Colors.transparent),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: darkPanel,
        modalBackgroundColor: darkPanel,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: const PopupMenuThemeData(color: darkRaised, surfaceTintColor: Colors.transparent),
      datePickerTheme: const DatePickerThemeData(backgroundColor: darkPanel, surfaceTintColor: Colors.transparent),
      timePickerTheme: const TimePickerThemeData(backgroundColor: darkPanel),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: darkRaised,
        contentTextStyle: TextStyle(color: Colors.white, fontFamilyFallback: arabicFontFallback),
        actionTextColor: Color(0xFF2DD4BF),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        labelStyle: TextStyle(color: Colors.white70),
        hintStyle: TextStyle(color: Colors.white38),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(
            fontFamilyFallback: arabicFontFallback,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  /// For the few screens drawn light (the exam bank and exam simulation).
  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: arabicFontFallback,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryColor,
        primary: primaryColor,
        secondary: secondaryColor,
        surface: surfaceColor,
      ),
      scaffoldBackgroundColor: surfaceColor,
      appBarTheme: const AppBarTheme(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 1.5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamilyFallback: arabicFontFallback,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
