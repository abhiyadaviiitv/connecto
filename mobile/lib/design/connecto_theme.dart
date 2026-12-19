import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

ThemeData connectoTheme(Color seed) {
  final (primary, container, onContainer) = switch (seed.toARGB32()) {
    0xFFBA3563 => (
      const Color(0xFFAD2A59),
      const Color(0xFFFFD9E0),
      const Color(0xFF3F0019),
    ),
    0xFF13766F => (
      const Color(0xFF006A64),
      const Color(0xFF9DF2E8),
      const Color(0xFF00201E),
    ),
    _ => (
      const Color(0xFF153DB6),
      const Color(0xFFDDE1FF),
      const Color(0xFF001454),
    ),
  };
  final colors = ColorScheme.fromSeed(seedColor: seed).copyWith(
    primary: primary,
    onPrimary: Colors.white,
    primaryContainer: container,
    onPrimaryContainer: onContainer,
    secondary: const Color(0xFF006A64),
    onSecondary: Colors.white,
    secondaryContainer: const Color(0xFF9DF2E8),
    onSecondaryContainer: const Color(0xFF00201E),
    surface: const Color(0xFFF9F9FF),
    surfaceBright: Colors.white,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: const Color(0xFFF0F3FF),
    surfaceContainer: const Color(0xFFEAEDF9),
    surfaceContainerHigh: const Color(0xFFE5E8F4),
    surfaceContainerHighest: const Color(0xFFDFE2EE),
    onSurface: const Color(0xFF171C24),
    onSurfaceVariant: const Color(0xFF444654),
    outline: const Color(0xFF747685),
    outlineVariant: const Color(0xFFC4C5D6),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: colors);
  final radius = BorderRadius.circular(18);
  final shape = RoundedRectangleBorder(borderRadius: radius);
  final control = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
    shape: WidgetStatePropertyAll(shape),
  );
  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    textTheme: base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontFamily: 'serif',
        fontSize: 32,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -.4,
        color: colors.onSurface,
      ),
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.1,
        color: colors.onSurface,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.5,
        color: colors.onSurface,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.43,
        color: colors.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: colors.onSurface,
      scrolledUnderElevation: 0,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surfaceBright,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLowest,
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    ),
    filledButtonTheme: FilledButtonThemeData(style: control),
    outlinedButtonTheme: OutlinedButtonThemeData(style: control),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.primaryContainer,
      height: 72,
      labelTextStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      shape: shape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: colors.surfaceContainerLow,
      selectedColor: colors.primaryContainer,
      side: BorderSide(color: colors.outlineVariant),
      shape: const StadiumBorder(),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
}

class ScreenIntro extends StatelessWidget {
  const ScreenIntro({
    required this.icon,
    required this.title,
    this.description,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: colors.surfaceContainerLow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surfaceBright,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(icon, color: colors.primary),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.headlineSmall),
                  if (description case final description?) ...[
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

LinearGradient profileBackdrop(ColorScheme colors) => const LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFFCE7EF), Color(0xFFF4EEFA), Color(0xFFE8F0FE)],
);
