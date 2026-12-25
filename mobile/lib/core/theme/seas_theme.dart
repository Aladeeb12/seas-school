import 'package:material_ui/material_ui.dart';

abstract final class SeasColors {
  static const navy = Color(0xFF142B4A);
  static const navyDark = Color(0xFF0C1D33);
  static const teal = Color(0xFF159C9A);
  static const gold = Color(0xFFD6A84B);
  static const canvas = Color(0xFFF4F7FA);
  static const ink = Color(0xFF1D2939);
  static const muted = Color(0xFF667085);
  static const border = Color(0xFFE4EAF0);
}

abstract final class SeasTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: SeasColors.navy,
      primary: SeasColors.navy,
      secondary: SeasColors.teal,
      surface: Colors.white,
      error: const Color(0xFFB42318),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: SeasColors.canvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: SeasColors.navy,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: SeasColors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: SeasColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: SeasColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: SeasColors.teal, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SeasColors.navy,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
