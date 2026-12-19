import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import '../model/app_color_slots.dart';
import '../model/icon_accent.dart';
import 'chart_colors.dart';

/// Fixed colours for apps: the same program has the same colour in every
/// chart, list and tooltip, and keeps it across restarts.
///
/// The colour follows the program's name (case-insensitive), so all
/// processes of one app share it. It is taken from the app's icon once the
/// icon has been read (see [learnIcon]): the colour covering most of the
/// icon, as it is, or another of the icon's colours where that one is too
/// close to an app on screen. Until then, and for apps whose icon is grey
/// or missing, a palette colour (see [AppColorSlots]).
/// Colour is never the only signal: the name
/// always stands next to a swatch, and the highlighted line in a chart is
/// also wider than the rest.
abstract final class ProcessColors {
  /// Ten distinct hues, darker steps on light surfaces and lighter ones on
  /// dark surfaces. Some pairs look alike with a colour-vision deficiency,
  /// which is why the name always comes with the colour.
  static const light = [
    Color(0xFF3B6FB6), // blue
    Color(0xFFD9661F), // orange
    Color(0xFF2E9C95), // teal
    Color(0xFFC93C3E), // red
    Color(0xFF3F8F3A), // green
    Color(0xFF9C5BB5), // purple
    Color(0xFFB8860B), // ochre
    Color(0xFFB5577A), // rose
    Color(0xFF5C7C99), // slate
    Color(0xFF7D6B4F), // brown
  ];

  static const dark = [
    Color(0xFF6FA0E6),
    Color(0xFFF29A55),
    Color(0xFF5CC8C0),
    Color(0xFFEE6E70),
    Color(0xFF72C26A),
    Color(0xFFC08FDB),
    Color(0xFFE3BF4A),
    Color(0xFFE58AB0),
    Color(0xFF8FAFCB),
    Color(0xFFB9A285),
  ];

  /// Which app has which colour: in the app, restored from and stored in
  /// the settings (see `main`); elsewhere (tests) kept in memory.
  static AppColorSlots slots = AppColorSlots(slotCount: light.length);

  /// The palette slot of the app [name].
  static int slotOf(String name) => slots.slotOf(name);

  /// The colour of the app [name] on light or [dark] surfaces.
  static Color forName(String name, {required bool dark}) {
    final key = name.toLowerCase();
    if (_recent.remove(key) || _recent.length < _recentCount) {
      _recent.add(key);
    } else {
      _recent
        ..remove(_recent.first)
        ..add(key);
    }
    _shownSince.putIfAbsent(key, DateTime.now);
    return _colorOf(key, dark: dark);
  }

  static Color _colorOf(String key, {required bool dark}) {
    final icon = _keptThisSession.contains(key) ? null : slots.iconColorOf(key);
    if (icon != null) return iconColor(icon, dark: dark);
    final palette = dark ? ProcessColors.dark : light;
    if (!slots.hasSlot(key)) _slotsGivenNow.add(key);
    return palette[slots.slotOf(
      key,
      fits: (slot) =>
          _distanceToOthers(key, palette[slot], dark: dark) >= minDistance,
    )];
  }

  /// How far [color] is from the nearest colour of the other apps on
  /// screen, on light or [dark] surfaces.
  static double _distanceToOthers(
    String key,
    Color color, {
    required bool dark,
    Set<String> yielding = const {},
  }) {
    final cam = Cam16.fromInt(color.toARGB32());
    var min = double.infinity;
    for (final other in _recent) {
      if (other == key || yielding.contains(other)) continue;
      // Only apps that have a colour already: asking would give them one.
      if (slots.iconColorOf(other) == null && !slots.hasSlot(other)) continue;
      final d = cam.distance(
        Cam16.fromInt(_colorOf(other, dark: dark).toARGB32()),
      );
      if (d < min) min = d;
    }
    return min;
  }

  /// The apps whose colour was asked for last, most recent last: the ones
  /// on screen. A colour taken from an icon keeps apart from theirs.
  static final _recent = <String>{};
  static const _recentCount = 24;

  /// When each app was first shown in this session.
  static final _shownSince = <String, DateTime>{};

  /// Apps given a palette slot in this session.
  static final _slotsGivenNow = <String>{};

  /// Apps that were shown in their palette colour for a while before their
  /// icon was read: they keep it until the next start, so no app changes
  /// colour while it is being looked at.
  static final _keptThisSession = <String>{};

  /// How long an app may be shown in its palette colour and still take
  /// its icon's colour at once: about the time it takes to read the icon.
  static const iconGrace = Duration(seconds: 3);

  /// Until when, after the start, apps shown before their icon was read
  /// still take its colour: reading the icons of all running apps takes
  /// a few seconds.
  static DateTime _settled = DateTime.now().add(const Duration(seconds: 15));

  /// How the chosen colour of an icon is varied when no colour of the
  /// icon stands apart from the apps on screen: tone (lightness, 0 to
  /// 100) moved away from the surface (darker on light surfaces, lighter
  /// on dark ones; negative: towards it), then hue turned by degrees.
  /// Same hue first, so it stays the icon's colour as far as it can.
  /// Variant 0 is the colour as it is in the icon.
  static const iconVariants = [
    (0.0, 0.0),
    (22.0, 0.0),
    (-22.0, 0.0),
    (12.0, 30.0),
    (12.0, -30.0),
    (0.0, 45.0),
    (0.0, -45.0),
    (22.0, 45.0),
    (22.0, -45.0),
  ];

  /// Below this distance (CAM16-UCS ΔE, as Material Color Utilities
  /// measures it) two app colours are too close to tell apart at a glance
  /// in a chart: two blues 16 apart in tone are about 8; the closest pair
  /// of the palette (blue and slate) is 6.7.
  static const minDistance = 8.0;

  /// Contrast an app colour needs against the chart's surface: 3:1, what
  /// WCAG asks of graphics such as chart lines.
  static const minContrast = 3.0;

  static final _lightSurfaceTone = Hct.fromInt(
    ChartColors.light.surface.toARGB32(),
  ).tone;
  static final _darkSurfaceTone = Hct.fromInt(
    ChartColors.dark.surface.toARGB32(),
  ).tone;

  /// The colour [icon] on light or [dark] surfaces: exactly the icon's
  /// colour where it has enough contrast against the surface, else the
  /// same hue and colourfulness just dark (or light) enough to have it.
  static Color iconColor(IconColor icon, {required bool dark}) {
    final (away, turn) = iconVariants[icon.variant % iconVariants.length];
    final source = Hct.fromInt(icon.argb);
    final surface = dark ? _darkSurfaceTone : _lightSurfaceTone;
    var tone = (source.tone + (dark ? away : -away)).clamp(0.0, 100.0);
    final step = dark ? 1.0 : -1.0;
    while (Contrast.ratioOfTones(tone, surface) < minContrast &&
        tone > 0 &&
        tone < 100) {
      tone += step;
    }
    if (away == 0 && turn == 0 && tone == source.tone) {
      return Color(icon.argb);
    }
    return Color(
      Hct.from((source.hue + turn) % 360, source.chroma, tone).toInt(),
    );
  }

  /// Which colour of the icon (its colours, the one covering most of it
  /// first) the app [name] gets: the first that is far enough from the
  /// colours of the other apps on screen, in light and dark. Only when
  /// none is, a lighter, darker or turned shade of them, in that order;
  /// if none of those is either, the farthest.
  ///
  /// The apps in [yielding] don't count: they will make way.
  static IconColor pickIconColor(
    String name,
    List<IconColor> colours, {
    Set<String> yielding = const {},
  }) {
    final key = name.toLowerCase();
    double nearest(IconColor candidate) => math.min(
      _distanceToOthers(
        key,
        iconColor(candidate, dark: false),
        dark: false,
        yielding: yielding,
      ),
      _distanceToOthers(
        key,
        iconColor(candidate, dark: true),
        dark: true,
        yielding: yielding,
      ),
    );

    IconColor? best;
    var bestDistance = -1.0;
    for (var v = 0; v < iconVariants.length; v++) {
      for (final colour in colours) {
        final candidate = IconColor(colour.argb, v);
        final d = nearest(candidate);
        if (d >= minDistance) return candidate;
        if (d > bestDistance) (best, bestDistance) = (candidate, d);
      }
    }
    return best!;
  }

  /// Takes the colour of the app [name] from its icon, [png], unless it
  /// already has one from its icon. Apps with a grey icon keep theirs.
  /// Once chosen, the colour is stored: the app has it on every start.
  static Future<void> learnIcon(String name, Uint8List png) async {
    if (slots.iconColorOf(name) != null) return;
    try {
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (data == null) return;
      takeIconColours(name, iconAccents(data.buffer.asUint8List()));
    } on Exception {
      // An icon that can't be read: the app keeps its palette colour.
    }
  }

  /// Gives the app [name] one of [colours], its icon's colours, unless it
  /// has one from its icon already. If it has been shown in its palette
  /// colour for longer than [iconGrace], it keeps that until the next
  /// start; the icon's colour is stored for then.
  static void takeIconColours(
    String name,
    List<IconColor> colours, {
    DateTime? now,
  }) {
    if (colours.isEmpty || slots.iconColorOf(name) != null) return;
    final key = name.toLowerCase();
    final shown = _shownSince[key];
    // In the first seconds after the start the icons of all running apps
    // are being read: colours may settle once, then they hold.
    final since = shown == null || shown.isAfter(_settled) ? shown : _settled;
    final at = now ?? DateTime.now();
    if (since != null && at.difference(since) > iconGrace) {
      _keptThisSession.add(key);
    }
    // While colours settle after the start, apps that just got a palette
    // colour (no icon colour of their own) make way for the icon's.
    final yielding = at.isBefore(_settled)
        ? {
            for (final other in _slotsGivenNow)
              if (other != key && slots.iconColorOf(other) == null) other,
          }
        : const <String>{};
    final chosen = pickIconColor(name, colours, yielding: yielding);
    slots.setIconColor(name, chosen);
    for (final other in yielding) {
      final close = [false, true].any(
        (dark) =>
            Cam16.fromInt(
              iconColor(chosen, dark: dark).toARGB32(),
            ).distance(Cam16.fromInt(_colorOf(other, dark: dark).toARGB32())) <
            minDistance,
      );
      // Chosen afresh, apart from the apps on screen, the next time it is
      // drawn.
      if (close) slots.forgetSlot(other);
    }
  }

  /// Forgets which apps were on screen and when, as on a new start whose
  /// first seconds ended at [settled] (tests and screenshots).
  static void forgetRecent({DateTime? settled}) {
    _settled = settled ?? DateTime.now();
    _recent.clear();
    _shownSince.clear();
    _slotsGivenNow.clear();
    _keptThisSession.clear();
  }

  /// The colour of the app [name] in the current theme.
  static Color of(BuildContext context, String name) =>
      forName(name, dark: Theme.of(context).brightness == Brightness.dark);
}

/// Whether [a] and [b] name the same app (case-insensitive, as Windows
/// treats program names).
bool sameApp(String a, String b) => a.toLowerCase() == b.toLowerCase();

/// A small dot in the colour of the app [name], placed before its name.
/// Decorative for screen readers: the name next to it says the same.
class ProcessSwatch extends StatelessWidget {
  const ProcessSwatch({
    super.key,
    required this.name,
    this.size = 8,
    this.color,
  });

  final String name;
  final double size;

  /// In place of the app's own colour, as where a chart draws it as part
  /// of "Other".
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color ?? ProcessColors.of(context, name),
        shape: BoxShape.circle,
      ),
    ),
  );
}
