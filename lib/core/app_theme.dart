import 'package:flutter/material.dart';

class AppTheme {
  static const _ocean = Color(0xFF06162D);
  static const _aqua = Color(0xFF43E0D3);
  static const _blue = Color(0xFF20B9D5);

  static ThemeData from(ColorScheme source) {
    final isDark = source.brightness == Brightness.dark;
    final scheme = source.copyWith(
      primary: _aqua,
      onPrimary: _ocean,
      secondary: _blue,
      onSecondary: _ocean,
      surface: isDark ? _ocean : const Color(0xFFF4FBFC),
    );
    final surface = isDark ? _ocean : const Color(0xFFF4FBFC);
    final raisedSurface =
        isDark ? const Color(0xFF0A1E38) : const Color(0xFFEAF6F7);
    final subtleAqua = _aqua.withValues(alpha: isDark ? 0.24 : 0.32);

    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      scaffoldBackgroundColor: surface,
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: isDark ? raisedSurface.withValues(alpha: 0.82) : raisedSurface,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: subtleAqua),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor:
            isDark ? raisedSurface.withValues(alpha: 0.65) : raisedSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: subtleAqua),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: subtleAqua),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: _aqua, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? _ocean.withValues(alpha: 0.94) : surface,
        indicatorColor: _aqua.withValues(alpha: isDark ? 0.14 : 0.2),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: _aqua.withValues(alpha: isDark ? 0.24 : 0.32),
          ),
        ),
        elevation: 0,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: _aqua,
        thumbColor: _aqua,
        overlayColor: _aqua.withValues(alpha: 0.14),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.onSurface.withValues(alpha: 0.1),
      ),
    );
  }
}
