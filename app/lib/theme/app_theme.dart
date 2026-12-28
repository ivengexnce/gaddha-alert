import 'package:flutter/material.dart';

/// Shared design tokens matching docs/01-screens-and-flows.md (WCAG AA, sunlight legible).
class AppColors {
  static const primaryLight = Color(0xFF0F5C5C);
  static const primaryContainerLight = Color(0xFFD6EFEF);
  static const bgLight = Color(0xFFF6F8F8);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const textLight = Color(0xFF101A1A);
  static const mutedLight = Color(0xFF475858);

  static const primaryDark = Color(0xFF3BA9A9);
  static const primaryContainerDark = Color(0xFF163B3B);
  static const bgDark = Color(0xFF0B1212);
  static const surfaceDark = Color(0xFF131E1E);
  static const textDark = Color(0xFFEDF4F4);
  static const mutedDark = Color(0xFF9EB2B2);

  static const warningLight = Color(0xFFB45309);
  static const warningBgLight = Color(0xFFFEF3C7);
  static const warningDark = Color(0xFFF59E0B);
  static const warningBgDark = Color(0xFF3B2606);

  static const dangerLight = Color(0xFFB91C1C);
  static const dangerBgLight = Color(0xFFFEE2E2);
  static const dangerDark = Color(0xFFF87171);
  static const dangerBgDark = Color(0xFF3B1010);

  static const successLight = Color(0xFF166534);
  static const successDark = Color(0xFF4ADE80);
}

class AppTheme {
  static const double cardOuterRadius = 20.0;
  static const double cardBorderWidth = 1.0;

  /// Universal concentric corner radius rule:
  /// - base: outer - border - padding
  /// - floor: outer / 2 for larger padding
  /// - recovery: smoothly relaxes back to originalInner as gap reaches 2 * outer
  static double concentricRadius({
    required double outer,
    double border = 1.0,
    required double padding,
    double originalInner = 12.0,
  }) {
    final gap = border + padding;
    final raw = outer - gap;
    final floor = outer / 2.0;
    final base = raw < floor ? floor : raw;
    if (gap <= floor) return raw;
    if (gap >= 2.0 * outer) return originalInner;
    final t = ((gap - floor) / (2.0 * outer - floor)).clamp(0.0, 1.0);
    return base + (originalInner - base) * t;
  }

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? AppColors.primaryDark : AppColors.primaryLight;
    final bg = isDark ? AppColors.bgDark : AppColors.bgLight;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final text = isDark ? AppColors.textDark : AppColors.textLight;
    final nestedBtnRadius = concentricRadius(
      outer: cardOuterRadius,
      border: cardBorderWidth,
      padding: 12.0,
      originalInner: 12.0,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: isDark ? const Color(0xFF062020) : Colors.white,
        primaryContainer:
            isDark ? AppColors.primaryContainerDark : AppColors.primaryContainerLight,
        onPrimaryContainer: text,
        secondary: isDark ? AppColors.warningDark : AppColors.warningLight,
        onSecondary: isDark ? Colors.black : Colors.white,
        error: isDark ? AppColors.dangerDark : AppColors.dangerLight,
        onError: isDark ? Colors.black : Colors.white,
        surface: surface,
        onSurface: text,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(56, 56),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(nestedBtnRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(56, 56),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(nestedBtnRadius),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardOuterRadius),
          side: BorderSide(
            width: cardBorderWidth,
            color: isDark ? const Color(0xFF263838) : const Color(0xFFD1DCDC),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor:
            isDark ? AppColors.primaryContainerDark : AppColors.primaryContainerLight,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: primary, size: 24);
          }
          return IconThemeData(
            color: isDark ? AppColors.mutedDark : AppColors.mutedLight,
            size: 24,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? primary
                : (isDark ? AppColors.mutedDark : AppColors.mutedLight),
          );
        }),
      ),
    );
  }
}
