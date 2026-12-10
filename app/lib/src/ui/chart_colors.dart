import 'package:material_ui/material_ui.dart';

/// Chart colours, taken from a CVD-validated categorical palette.
///
/// Each metric keeps its slot everywhere in the app (colour follows the
/// entity), with separate steps for light and dark surfaces.
@immutable
class ChartColors extends ThemeExtension<ChartColors> {
  const ChartColors({
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
    required this.grid,
    required this.cpu,
    required this.memory,
    required this.disk,
    required this.network,
    required this.gpu,
    required this.sensors,
  });

  final Color surface;
  final Color textPrimary;
  final Color textSecondary;
  final Color grid;

  /// Categorical slot 1.
  final Color cpu;

  /// Categorical slot 2.
  final Color memory;

  /// Categorical slot 3 (aqua): disk.
  final Color disk;

  /// Categorical slot 4 (yellow): network.
  final Color network;

  /// Categorical slot 5 (magenta): GPU.
  final Color gpu;

  /// Categorical slot 6 (violet): temperatures, fans, clock and battery.
  final Color sensors;

  static const light = ChartColors(
    surface: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF191919),
    textSecondary: Color(0xFF666666),
    grid: Color(0xFFE5E5E5),
    cpu: Color(0xFF257DE0),
    memory: Color(0xFFF47230),
    disk: Color(0xFF00B894),
    network: Color(0xFFF2A600),
    gpu: Color(0xFFEE7FAC),
    sensors: Color(0xFF8A63D2),
  );

  static const dark = ChartColors(
    surface: Color(0xFF191919),
    textPrimary: Color(0xFFEFEFEF),
    textSecondary: Color(0xFF9C9C9C),
    grid: Color(0xFF333333),
    cpu: Color(0xFF338CED),
    memory: Color(0xFFE76624),
    disk: Color(0xFF00A888),
    network: Color(0xFFD28E05),
    gpu: Color(0xFFE24D8B),
    sensors: Color(0xFF9D7BEA),
  );

  /// The same series colours on other surfaces: chart backgrounds, grid
  /// and text follow the app's panels.
  ChartColors onSurfaces({
    required Color surface,
    required Color grid,
    required Color textPrimary,
    required Color textSecondary,
  }) => ChartColors(
    surface: surface,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    grid: grid,
    cpu: cpu,
    memory: memory,
    disk: disk,
    network: network,
    gpu: gpu,
    sensors: sensors,
  );

  static ChartColors of(BuildContext context) =>
      Theme.of(context).extension<ChartColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  ChartColors copyWith() => this;

  @override
  ChartColors lerp(ChartColors? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

/// Status colours (fixed, never themed). They always come with an icon and
/// a label, never colour alone.
abstract final class StatusColors {
  static const good = Color(0xFF0AAC23);
  static const warning = Color(0xFFFBB315);
  static const critical = Color(0xFFDC3C3D);
}
