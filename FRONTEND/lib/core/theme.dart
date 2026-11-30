import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colors taken from the official City of Cabadbaran seal:
/// seal blue, rope gold, map greens, and the red stars.
class AppColors {
  static const navy = Color(0xFF0B3C8C);
  static const navyDark = Color(0xFF082B66);
  static const seal = Color(0xFF1590E6);
  static const gold = Color(0xFFF2C94C);
  static const forest = Color(0xFF2E8B3A);
  static const lime = Color(0xFF8DC63F);
  static const star = Color(0xFFE0312B);

  static const canvas = Color(0xFFF2F6FC);
  static const panel = Color(0xFFEAF2FD);
  static const ink = Color(0xFF14233C);
  static const muted = Color(0xFF475569);
  static const line = Color(0xFFE0E8F3);
}

extension ThemeContextX on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  ColorScheme get cs => Theme.of(this).colorScheme;
  Color get cardBg => Theme.of(this).cardColor;
  Color get panelBg => cs.surfaceContainerHighest;
  Color get borderCol => cs.outlineVariant;
  Color get inkCol => cs.onSurface;
  Color get mutedCol => cs.onSurfaceVariant;
  Color get accentCol => isDark ? const Color(0xFF60A5FA) : AppColors.navy;
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.navy,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.navy,
    onPrimary: Colors.white,
    secondary: AppColors.forest,
    onSecondary: Colors.white,
    tertiary: AppColors.gold,
    onTertiary: AppColors.ink,
    error: AppColors.star,
    onError: Colors.white,
    surface: Colors.white,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerHighest: AppColors.panel,
    outline: AppColors.line,
    outlineVariant: AppColors.line,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
    bodyColor: AppColors.ink,
    displayColor: AppColors.ink,
  );

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: w),
      );

  return base.copyWith(
    scaffoldBackgroundColor: AppColors.canvas,
    cardColor: Colors.white,
    dividerColor: AppColors.line,
    textTheme: text,
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.ink,
      contentTextStyle: TextStyle(color: Colors.white),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.iOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.windows: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.macOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.linux: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.fuchsia: NoAnimationPageTransitionsBuilder(),
      },
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(AppColors.line),
      enabledBorder: border(AppColors.line),
      focusedBorder: border(AppColors.navy, 1.8),
      errorBorder: border(AppColors.star),
      focusedErrorBorder: border(AppColors.star, 1.8),
      labelStyle: const TextStyle(color: AppColors.muted),
      hintStyle: const TextStyle(color: AppColors.muted),
      helperStyle: const TextStyle(color: AppColors.muted),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 50),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.navy,
        textStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

ThemeData buildDarkTheme() {
  const darkBg = Color(0xFF0F172A);
  const darkCard = Color(0xFF1E293B);
  const darkPanel = Color(0xFF273549);
  const darkBorder = Color(0xFF334155);
  const darkInk = Color(0xFFF1F5F9);
  const darkMuted = Color(0xFFCBD5E1);
  const darkAccent = Color(0xFF60A5FA);

  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.seal,
    brightness: Brightness.dark,
  ).copyWith(
    primary: darkAccent,
    onPrimary: const Color(0xFF0F172A),
    secondary: AppColors.lime,
    onSecondary: const Color(0xFF0F172A),
    tertiary: AppColors.gold,
    onTertiary: const Color(0xFF0F172A),
    error: const Color(0xFFF87171),
    onError: const Color(0xFF0F172A),
    surface: darkCard,
    onSurface: darkInk,
    onSurfaceVariant: darkMuted,
    surfaceContainerHighest: darkPanel,
    outline: darkBorder,
    outlineVariant: darkBorder,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: Brightness.dark);
  final text = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
    bodyColor: darkInk,
    displayColor: darkInk,
  );

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: w),
      );

  return base.copyWith(
    scaffoldBackgroundColor: darkBg,
    cardColor: darkCard,
    dividerColor: darkBorder,
    textTheme: text,
    cardTheme: CardThemeData(
      color: darkCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: darkCard,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dividerTheme: const DividerThemeData(color: darkBorder),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: darkPanel,
      contentTextStyle: TextStyle(color: darkInk),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.iOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.windows: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.macOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.linux: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.fuchsia: NoAnimationPageTransitionsBuilder(),
      },
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: darkCard,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(darkBorder),
      enabledBorder: border(darkBorder),
      focusedBorder: border(darkAccent, 1.8),
      errorBorder: border(const Color(0xFFF87171)),
      focusedErrorBorder: border(const Color(0xFFF87171), 1.8),
      labelStyle: const TextStyle(color: darkMuted),
      hintStyle: const TextStyle(color: darkMuted),
      helperStyle: const TextStyle(color: darkMuted),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.seal,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 50),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: darkAccent,
        textStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// Disables the default Material 3 zoom/minimize-maximize transition across all screens.
class NoAnimationPageTransitionsBuilder extends PageTransitionsBuilder {
  const NoAnimationPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

