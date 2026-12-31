import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const graphite = Color(0xFF14181F);
  static const graphiteSoft = Color(0xFF232A35);
  static const accent = Color(0xFFC2410C);
  static const canvas = Color(0xFFF5F6F8);
  static const line = Color(0xFFE1E4EA);
  static const muted = Color(0xFF5B6472);
  static const ok = Color(0xFF166534);
  static const warn = Color(0xFF92400E);
  static const danger = Color(0xFFB42318);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    primary: AppColors.accent,
    error: AppColors.danger,
    surface: Colors.white,
    surfaceContainerHigh: Colors.white,
    surfaceContainer: Colors.white,
    onSurface: AppColors.graphite,
    onSurfaceVariant: AppColors.muted,
    outline: const Color(0xFF9AA2AF),
  );
  final radius = BorderRadius.circular(8);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Roboto',
    scaffoldBackgroundColor: AppColors.canvas,
    dividerColor: AppColors.line,
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: radius),
      filled: true,
      fillColor: Colors.white,
      errorMaxLines: 3,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
