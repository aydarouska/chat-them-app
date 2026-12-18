import 'package:flutter/material.dart';

/// ألوان وثيم التطبيق — هوية Chat Them: بنفسجي غامق مع لمسة تركواز
class AppTheme {
  AppTheme._();

  static const seed = Color(0xFF5B3CC4);
  static const accent = Color(0xFF14B8A6);
  static const readTick = Color(0xFF38BDF8); // لون الصح الزرقا

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness, secondary: accent);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      // خط Cairo لو متضاف، وإلا الخط الافتراضي للنظام (بيدعم العربي)
      fontFamilyFallback: const ['Cairo', 'Roboto'],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  /// لون فقاعة رسايلي ورسايل الآخرين
  static Color myBubble(BuildContext context) => Theme.of(context).colorScheme.primaryContainer;
  static Color otherBubble(BuildContext context) => Theme.of(context).colorScheme.surfaceContainerHighest;
}
