import 'package:material_ui/material_ui.dart';

import 'chart_colors.dart';

/// Blue of the app icon; the colour scheme grows from it.
const brandColor = Color(0xFF2563EB);

/// The app's look in [brightness]: calm surfaces, a header and navigation
/// on the page's own background, separated by thin lines instead of grey
/// fills.
ThemeData appTheme(Brightness brightness) {
  final chart = brightness == Brightness.dark
      ? ChartColors.dark
      : ChartColors.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: brandColor,
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: scheme,
    extensions: [chart],
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: 56,
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surface,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: chart.grid),
        borderRadius: BorderRadius.circular(12),
      ),
    ),
  );
}
