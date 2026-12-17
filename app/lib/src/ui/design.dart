// The design system of GlassTask: tokens (space, radii, type, status colours,
// elevation, motion, control sizes) and the few shared components built from
// them (panels with a header, segmented toggles, status badges).
//
// The rules behind it are in docs/ui-quality-checklist.md: one spacing
// scale (V1), one type scale (V3), one radius scale (V5), rare elevation
// (V6), colours with a job (V7), short motion that respects "reduce motion"
// (M1–M3), and controls that never move when clicked (L1/L2). A literal
// size, colour or duration in a widget should come from here, or say in a
// comment why not.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// The spacing scale (V1): every gap and padding between components is one
/// of these.
abstract final class Space {
  /// Inside small parts only (a swatch and its label).
  static const xxs = 2.0;
  static const xs = 4.0;

  /// Between an icon and its label.
  static const iconGap = 6.0;
  static const sm = 8.0;

  /// Between panels; inside dense panels.
  static const md = 12.0;

  /// Inside panels.
  static const lg = 16.0;

  /// Page margin on wide windows; between sections.
  static const xl = 24.0;
  static const xxl = 32.0;

  /// The page margin at [width]: 16 on narrow windows, 24 otherwise.
  static double page(double width) => width < Breakpoints.medium ? lg : xl;
}

/// Where layouts change (R1).
abstract final class Breakpoints {
  /// From here on: medium (tablet, small window).
  static const medium = 640.0;

  /// From here on: wide (desktop).
  static const wide = 1100.0;
}

/// The radius scale (V5).
abstract final class Radii {
  /// Chips, bars, swatches.
  static const sm = 4.0;

  /// Controls and panels.
  static const md = AppTokens.radius;

  /// Dialogs, popovers, sheets.
  static const lg = 10.0;

  static final small = BorderRadius.circular(sm);
  static final medium = BorderRadius.circular(md);
  static final large = BorderRadius.circular(lg);
}

/// Motion (M1–M3): short, the same few durations everywhere, none under
/// "reduce motion".
abstract final class Motion {
  /// Hover, press, small state changes.
  static const fast = Duration(milliseconds: 150);

  /// Expand and collapse, popovers in and out, fades between views.
  static const normal = Duration(milliseconds: 200);

  /// Sheets and page-sized changes.
  static const slow = Duration(milliseconds: 250);

  /// Things that appear.
  static const enter = Curves.easeOutCubic;

  /// Things that leave.
  static const exit = Curves.easeInCubic;

  /// [duration], or none when the system asks for less motion.
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : duration;
}

/// Elevation (V6): panels are flat; only what floats above the page casts a
/// shadow, and all of it the same one.
abstract final class Elevation {
  /// Popovers, menus and the side sheet.
  static List<BoxShadow> floating(Brightness brightness) => [
    BoxShadow(
      color: brightness == Brightness.dark
          ? const Color(0x66000000)
          : const Color(0x1F0B1020),
      blurRadius: 12,
      offset: const Offset(0, 4),
    ),
  ];
}

/// The height of every control in a toolbar row (search field, segmented
/// toggles, buttons), so a row of them lines up: dense on desktop, a touch
/// target on phones (H1).
abstract final class ControlSize {
  static const dense = 32.0;
  static const touch = 40.0;

  static double of(BuildContext context) =>
      Theme.of(context).visualDensity == VisualDensity.compact ||
          Theme.of(context).visualDensity.vertical < 0
      ? dense
      : touch;
}

/// The type roles (V3, V4). Text in Inter, live numbers in JetBrains Mono
/// with equally wide digits.
abstract final class AppText {
  /// The big value of an overview tile ("25%", "6.2 MB/s"): one size for
  /// all tiles, words included.
  static TextStyle? tileValue(BuildContext context) =>
      numberStyle(Theme.of(context).textTheme.headlineSmall)
          ?.copyWith(fontSize: 22, fontWeight: FontWeight.w500, height: 1.2);

  /// A value in a panel header or a table cell.
  static TextStyle? value(BuildContext context) =>
      numberStyle(Theme.of(context).textTheme.bodyMedium)
          ?.copyWith(fontWeight: FontWeight.w500);

  /// A panel's title ("CPU usage", "Event track").
  static TextStyle? panelTitle(BuildContext context) =>
      Theme.of(context).textTheme.titleSmall;

  /// The small upper-case heading of a tile ("CPU").
  static TextStyle? tileHeading(BuildContext context) =>
      panelHeadingStyle(context);

  /// Secondary text under a value or a title.
  static TextStyle? caption(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: AppTokens.of(context).muted);
}

/// The tone of an assessment (V7): always shown with an icon and a word,
/// never by colour alone.
enum Tone { good, warning, critical, neutral }

/// Status colours that keep their contrast (≥ 3:1 for icons, ≥ 4.5:1 for
/// text) on the panel colour of each look.
abstract final class ToneColors {
  static Color of(BuildContext context, Tone tone) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (tone) {
      Tone.good => dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
      Tone.warning => dark ? const Color(0xFFFBBF24) : const Color(0xFF9A6700),
      Tone.critical => dark ? const Color(0xFFF87171) : const Color(0xFFC62828),
      Tone.neutral => AppTokens.of(context).muted,
    };
  }

  /// Filled glyphs: a status reads as a sign, not as a button.
  static IconData icon(Tone tone) => switch (tone) {
    Tone.good => Icons.check_circle,
    Tone.warning => Icons.warning_rounded,
    Tone.critical => Icons.error,
    Tone.neutral => Icons.info_outline,
  };
}

/// A value with its unit, e.g. "25 %" or "6.2 MB/s": the number in the
/// number font (equal digit widths, L4), the unit in the text font, smaller
/// and muted (V4). The text stays exactly [value], so a German "25 %" gets
/// no wide monospaced space, and finding it by its text still works.
class ValueText extends StatelessWidget {
  const ValueText(
    this.value, {
    super.key,
    this.style,
    this.unitScale = 0.68,
    this.textAlign,
  });

  final String value;

  /// The number's style; [numberStyle] is applied.
  final TextStyle? style;

  /// The unit's size relative to the number's.
  final double unitScale;
  final TextAlign? textAlign;

  static final _split = RegExp(r'^([+\-−]?\d[\d.,]*)(\s*)(\D.*)$');

  @override
  Widget build(BuildContext context) {
    final style = numberStyle(this.style ?? DefaultTextStyle.of(context).style);
    final match = _split.firstMatch(value);
    if (match == null) {
      return Text(value, style: style, maxLines: 1, textAlign: textAlign);
    }
    final size = style?.fontSize ?? 14;
    final unit = TextStyle(
      fontFamily: textFont,
      fontFeatures: const [],
      fontSize: size * unitScale,
      fontWeight: FontWeight.w500,
      color: AppTokens.of(context).muted,
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: match[1]),
          // The space before a unit ("25 %" in German) stays in the text,
          // but thin.
          if (match[2]!.isNotEmpty)
            TextSpan(
              text: match[2],
              style: unit.copyWith(fontSize: size * 0.55),
            ),
          TextSpan(text: match[3], style: unit),
        ],
      ),
      style: style,
      maxLines: 1,
      textAlign: textAlign,
    );
  }
}

/// A word with its icon in the colour of its [tone], e.g. "Relaxed" or
/// "Almost full".
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.tone,
    required this.label,
    this.style,
  });

  final Tone tone;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final color = ToneColors.of(context, tone);
    final style =
        this.style ??
        Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontWeight: FontWeight.w600);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(ToneColors.icon(tone), size: 16, color: color),
        const SizedBox(width: Space.xs + Space.xxs),
        Flexible(
          child: Text(
            label,
            style: style?.copyWith(color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// A flat panel (V2, V6): the panel colour, a 1 px border, the medium
/// radius and one padding for all panels – [Space.lg], or [Space.md] when
/// [dense].
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.header,
    this.dense = false,
    this.padding,
  });

  final Widget child;

  /// Usually a [PanelHeader].
  final Widget? header;
  final bool dense;

  /// Overrides the padding, e.g. for a table that reaches the edges.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final inset = dense ? Space.md : Space.lg;
    return Material(
      color: tokens.panel,
      shape: RoundedRectangleBorder(
        borderRadius: Radii.medium,
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding ?? EdgeInsets.all(inset),
        child: header == null
            ? child
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  header!,
                  const SizedBox(height: Space.sm),
                  child,
                ],
              ),
      ),
    );
  }
}

/// The header row of a panel (L2, T1): the title on the left, then
/// optional [trailing] parts – a value, a toggle – on the right, in one
/// row of fixed height.
///
/// The trailing parts keep their size and order, so a value that changes or
/// a legend that comes and goes never moves the toggle beside it; the title
/// is what gives way, and ends in "…" with a tooltip when it has to.
class PanelHeader extends StatelessWidget {
  const PanelHeader({
    super.key,
    required this.title,
    this.titleKey,
    this.info,
    this.leading,
    this.trailing = const [],
  });

  final String title;
  final Key? titleKey;

  /// A plain-language explanation behind an ⓘ next to the title.
  final String? info;

  /// Before the title, e.g. a colour swatch.
  final Widget? leading;

  /// Right-aligned, in this order, [Space.md] apart.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SizedBox(
      height: ControlSize.dense,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: Space.sm)],
          // All the room left of the trailing parts; the title takes what
          // it needs of it and gives way first.
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Tooltip(
                    message: title,
                    waitDuration: const Duration(milliseconds: 800),
                    excludeFromSemantics: true,
                    child: Text(
                      title,
                      key: titleKey,
                      style: AppText.panelTitle(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (info != null) ...[
                  const SizedBox(width: Space.xs + Space.xxs),
                  Tooltip(
                    message: info,
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Icon(
                      Icons.info_outline,
                      size: 16,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          for (final t in trailing) ...[const SizedBox(width: Space.md), t],
        ],
      ),
    );
  }
}

/// One choice of a [SegmentedToggle].
@immutable
class ToggleOption<T> {
  const ToggleOption(
    this.value,
    this.label, {
    this.icon,
    this.leading,
    this.key,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;

  /// A drawn symbol instead of an [icon] (e.g. a line style).
  final Widget? leading;
  final Key? key;
  final bool enabled;
}

/// A segmented toggle with the rules of the checklist built in:
///
/// * Every segment is as wide as the widest one, and the selected one gets
///   no extra check mark, so choosing never changes the toggle's size and
///   nothing moves (L1).
/// * One height for all toggles, the same as the other controls of a
///   toolbar row ([ControlSize]).
/// * With [compact], the icons only, and their names in tooltips (R3); the
///   choice of compact or not depends on the window, never on the
///   selection.
class SegmentedToggle<T> extends StatelessWidget {
  const SegmentedToggle({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.compact = false,
    this.dense = false,
  });

  final List<ToggleOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Icons only (needs an icon on every option).
  final bool compact;

  /// Smaller (for a toggle in a panel header): 28 px instead of the control
  /// height, still above the 24 px minimum target (H1).
  final bool dense;

  @override
  Widget build(BuildContext context) {
    assert(
      !compact || options.every((o) => o.icon != null || o.leading != null),
      'a compact toggle shows icons only',
    );
    final text = Theme.of(context).textTheme;
    final height = dense ? 28.0 : ControlSize.of(context);
    return SizedBox(
      height: height,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        style: ButtonStyle(
          // A segmented button is 40 px high plus its density's
          // adjustment (4 px per step), whatever its minimum size says.
          visualDensity: VisualDensity(vertical: (height - 40) / 4),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: Space.md),
          ),
          textStyle: WidgetStatePropertyAll(
            (dense ? text.labelMedium : text.labelLarge)?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
          iconSize: const WidgetStatePropertyAll(16),
        ),
        segments: [
          for (final o in options)
            ButtonSegment<T>(
              value: o.value,
              enabled: o.enabled,
              icon: o.leading ?? (o.icon == null ? null : Icon(o.icon)),
              tooltip: compact ? o.label : null,
              label: compact
                  ? null
                  : Text(
                      o.label,
                      key: o.key,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
        ],
        selected: {selected},
        onSelectionChanged: (s) => onChanged(s.single),
      ),
    );
  }
}

/// Whether this is a desktop look (dense controls, hover).
bool get isDesktopPlatform => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.macOS => true,
  _ => false,
};

/// The operating system as the `os` select in localised strings names it:
/// `windows`, `macos` or `linux` (anything else reads as `other`).
String get platformOs => switch (defaultTargetPlatform) {
  TargetPlatform.windows => 'windows',
  TargetPlatform.macOS => 'macos',
  TargetPlatform.linux => 'linux',
  _ => 'other',
};
