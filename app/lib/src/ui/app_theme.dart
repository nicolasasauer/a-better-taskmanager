import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'chart_colors.dart';

/// Blue of the app icon.
const brandColor = Color(0xFF2563EB);

/// Text font: Inter.
const textFont = 'Inter';

/// Font for numbers that update live: JetBrains Mono, every digit equally
/// wide, so values don't jump while they change.
const numberFont = 'JetBrains Mono';

/// The design tokens of the app's look: a dense, calm tool. Flat panels on a
/// darker page, separated by thin borders, small radii, numbers in a
/// monospaced font.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.page,
    required this.panel,
    required this.subtle,
    required this.border,
    required this.text,
    required this.muted,
    required this.accent,
  });

  /// Behind everything.
  final Color page;

  /// Cards, tiles and charts.
  final Color panel;

  /// Hover, selection and inner fills (tracks of bars, code boxes).
  final Color subtle;

  /// Lines between and around panels.
  final Color border;

  final Color text;

  /// Secondary text; at least 4.5:1 on [panel] and [page].
  final Color muted;

  final Color accent;

  /// Corner radius of panels and controls.
  static const radius = 6.0;

  /// Space between panels.
  static const gap = 12.0;

  static const dark = AppTokens(
    page: Color(0xFF0B0D12),
    panel: Color(0xFF11141B),
    subtle: Color(0xFF1A1F2B),
    border: Color(0xFF1F2430),
    text: Color(0xFFE6E8EE),
    muted: Color(0xFF9AA3B5),
    accent: Color(0xFF7C9CFF),
  );

  static const light = AppTokens(
    page: Color(0xFFF5F6F8),
    panel: Color(0xFFFFFFFF),
    subtle: Color(0xFFEEF0F4),
    border: Color(0xFFE1E4EA),
    text: Color(0xFF151821),
    muted: Color(0xFF586173),
    accent: Color(0xFF3B5FDB),
  );

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(AppTokens? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

/// [style] with the number font and equally wide digits, for values that
/// update while you look at them.
TextStyle? numberStyle(TextStyle? style) => style?.copyWith(
  fontFamily: numberFont,
  fontFeatures: const [FontFeature.tabularFigures()],
  letterSpacing: 0,
);

/// The small upper-case heading of a panel ("CPU", "PROCESSES").
TextStyle? panelHeadingStyle(BuildContext context) =>
    Theme.of(context).textTheme.labelMedium?.copyWith(
      color: AppTokens.of(context).muted,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.5,
    );

/// A colour as a light tint for fills (selection, tonal buttons).
Color tint(Color c) => c.withValues(alpha: 0.16);

/// The app's look in [brightness].
ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final t = dark ? AppTokens.dark : AppTokens.light;
  final chart = (dark ? ChartColors.dark : ChartColors.light).onSurfaces(
    surface: t.panel,
    grid: t.subtle,
    textPrimary: t.text,
    textSecondary: t.muted,
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: brandColor,
        brightness: brightness,
      ).copyWith(
        // Every role from the tokens, so no tint of the seed colour is
        // left anywhere (design review C4): the accent and its tint for
        // primary and secondary, amber for tertiary (e.g. "suspended"),
        // and the critical tone for errors.
        primary: t.accent,
        onPrimary: dark ? t.page : Colors.white,
        primaryContainer: Color.alphaBlend(tint(t.accent), t.panel),
        onPrimaryContainer: t.text,
        secondary: t.accent,
        onSecondary: dark ? t.page : Colors.white,
        secondaryContainer: Color.alphaBlend(tint(t.accent), t.panel),
        onSecondaryContainer: t.text,
        tertiary: dark ? const Color(0xFFFBBF24) : const Color(0xFF9A6700),
        onTertiary: dark ? t.page : Colors.white,
        tertiaryContainer: Color.alphaBlend(
          tint(dark ? const Color(0xFFFBBF24) : const Color(0xFF9A6700)),
          t.panel,
        ),
        onTertiaryContainer: t.text,
        error: dark ? const Color(0xFFF87171) : const Color(0xFFC62828),
        onError: dark ? t.page : Colors.white,
        errorContainer: Color.alphaBlend(
          tint(dark ? const Color(0xFFF87171) : const Color(0xFFC62828)),
          t.panel,
        ),
        onErrorContainer: dark
            ? const Color(0xFFFCA5A5)
            : const Color(0xFF8E1B1B),
        inverseSurface: dark ? t.text : const Color(0xFF1F2430),
        onInverseSurface: dark ? t.page : t.panel,
        inversePrimary: t.accent,
        surface: t.page,
        surfaceContainerLowest: t.page,
        surfaceContainerLow: t.panel,
        surfaceContainer: t.panel,
        surfaceContainerHigh: t.subtle,
        surfaceContainerHighest: t.subtle,
        onSurface: t.text,
        onSurfaceVariant: t.muted,
        outline: dark ? const Color(0xFF3A4252) : const Color(0xFFC4C9D2),
        outlineVariant: t.border,
        surfaceTint: Colors.transparent,
      );
  final base = ThemeData(brightness: brightness, fontFamily: textFont);
  final text = base.textTheme
      .copyWith(
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontSize: 26,
          fontWeight: FontWeight.w500,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        titleSmall: base.textTheme.titleSmall?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 14),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 13),
        bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 12),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        labelMedium: base.textTheme.labelMedium?.copyWith(fontSize: 12),
        labelSmall: base.textTheme.labelSmall?.copyWith(fontSize: 11),
      )
      .apply(bodyColor: t.text, displayColor: t.text);
  final radius = BorderRadius.circular(AppTokens.radius);
  final controlShape = RoundedRectangleBorder(borderRadius: radius);
  final desktop = switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.linux ||
    TargetPlatform.macOS => true,
    _ => false,
  };
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: textFont,
    textTheme: text,
    extensions: [chart, t],
    // Desktop gets the dense controls of a tool; touch keeps its targets.
    visualDensity: desktop ? VisualDensity.compact : VisualDensity.standard,
    scaffoldBackgroundColor: t.page,
    canvasColor: t.page,
    splashFactory: InkSparkle.splashFactory,
    hoverColor: t.subtle.withValues(alpha: 0.6),
    appBarTheme: AppBarTheme(
      backgroundColor: t.page,
      foregroundColor: t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: 48,
      titleTextStyle: text.titleSmall,
      shape: Border(bottom: BorderSide(color: t.border)),
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: t.page,
      indicatorColor: t.subtle,
      indicatorShape: controlShape,
      selectedIconTheme: IconThemeData(color: t.text, size: 20),
      unselectedIconTheme: IconThemeData(color: t.muted, size: 20),
      selectedLabelTextStyle: text.labelSmall?.copyWith(
        color: t.text,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: text.labelSmall?.copyWith(color: t.muted),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.panel,
      indicatorColor: t.subtle,
      surfaceTintColor: Colors.transparent,
      height: 64,
    ),
    dividerTheme: DividerThemeData(color: t.border, space: 1, thickness: 1),
    cardTheme: CardThemeData(
      color: t.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: t.border),
        borderRadius: radius,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: t.border),
        borderRadius: BorderRadius.circular(10),
      ),
      titleTextStyle: text.titleLarge,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.panel,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: t.border),
        borderRadius: radius,
      ),
      textStyle: text.bodyMedium,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(t.panel),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            side: BorderSide(color: t.border),
            borderRadius: radius,
          ),
        ),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF232937) : const Color(0xFF1F2430),
        borderRadius: radius,
      ),
      // Digits of one width: a hint with live numbers in it keeps its
      // line breaks while they change.
      textStyle: text.bodySmall?.copyWith(
        color: const Color(0xFFE6E8EE),
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      waitDuration: const Duration(milliseconds: 400),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: t.panel,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: t.accent, width: 1.5),
      ),
      hintStyle: text.bodyMedium?.copyWith(color: t.muted),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(controlShape),
        side: WidgetStatePropertyAll(BorderSide(color: t.border)),
        textStyle: WidgetStatePropertyAll(text.labelLarge),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? t.subtle : t.panel,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? t.text : t.muted,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: controlShape,
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: controlShape,
        side: BorderSide(color: t.border),
        foregroundColor: t.text,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: controlShape,
        textStyle: text.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: controlShape),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.panel,
      selectedColor: t.subtle,
      side: BorderSide(color: t.border),
      shape: controlShape,
      labelStyle: text.labelMedium?.copyWith(color: t.text),
    ),
    listTileTheme: ListTileThemeData(
      shape: controlShape,
      selectedTileColor: t.subtle,
      iconColor: t.muted,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: controlShape,
    ),
    scrollbarTheme: ScrollbarThemeData(
      radius: const Radius.circular(4),
      thickness: const WidgetStatePropertyAll(6),
      thumbColor: WidgetStatePropertyAll(scheme.outline),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: t.subtle,
      color: t.accent,
    ),
  );
}
