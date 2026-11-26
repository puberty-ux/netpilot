import 'package:flutter/material.dart';

/// NetPilot palette: deep navy surfaces with a teal accent.
class NP {
  static const bg = Color(0xFF0B1020);
  static const surface = Color(0xFF141B2E);
  static const surface2 = Color(0xFF1C2540);
  static const line = Color(0xFF263052);
  static const text = Color(0xFFE8ECF7);
  static const muted = Color(0xFF8C97B5);
  static const accent = Color(0xFF2DD4BF);
  static const accent2 = Color(0xFF60A5FA);
  static const good = Color(0xFF34D399);
  static const warn = Color(0xFFFBBF24);
  static const bad = Color(0xFFF87171);
  static const download = Color(0xFF60A5FA);
  static const upload = Color(0xFFC084FC);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        onPrimary: Color(0xFF042F2A),
        secondary: accent2,
        surface: surface,
        onSurface: text,
        error: bad,
      ),
      scaffoldBackgroundColor: bg,
    );
    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
            fontSize: 22, fontWeight: FontWeight.w700, color: text),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: accent.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.all(
            const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        labelStyle: const TextStyle(color: muted),
      ),
      dividerColor: line,
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: surface2,
        contentTextStyle: TextStyle(color: text),
      ),
    );
  }
}
