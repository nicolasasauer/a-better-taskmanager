import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import '../model/app_color_slots.dart';
import '../model/icon_accent.dart';

/// Fixed colours for apps: the same program has the same colour in every
/// chart, list and tooltip, and keeps it across restarts.
///
/// The colour follows the program's name (case-insensitive), so all
/// processes of one app share it. It is taken from the app's icon once the
/// icon has been read (see [learnIcon]): the icon's accent hue, drawn at a
/// lightness that reads on the chart's surface. Until then, and for apps
/// whose icon is grey or missing, a palette colour (see [AppColorSlots]).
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
    return _colorOf(key, dark: dark);
  }

  static Color _colorOf(String key, {required bool dark}) {
    final icon = slots.iconColorOf(key);
    if (icon != null) return iconColor(icon, dark: dark);
    final palette = dark ? ProcessColors.dark : light;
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
  }) {
    final cam = Cam16.fromInt(color.toARGB32());
    var min = double.infinity;
    for (final other in _recent) {
      if (other == key) continue;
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

  /// How a colour from an icon is varied when its plain form is too close
  /// to the colour of an app on screen: hue turned by degrees, tone
  /// (lightness, 0 to 100) moved. Small steps first, so it stays the
  /// icon's colour as far as it can.
  static const iconVariants = [
    (0.0, 0.0),
    (0.0, -20.0),
    (0.0, 18.0),
    (30.0, -10.0),
    (-30.0, 9.0),
    (45.0, 0.0),
    (-45.0, 0.0),
    (45.0, -20.0),
    (-45.0, 18.0),
  ];

  /// Below this distance (CAM16-UCS ΔE, as Material Color Utilities
  /// measures it) two app colours are too close to tell apart at a glance
  /// in a chart, as stacked areas: a step of 20 in tone is about 9.5
  /// (the closest pair of the palette, blue and slate, is 6.7 apart).
  static const minDistance = 9.0;

  /// The colour [icon] on light or [dark] surfaces: the icon's hue, vivid
  /// enough to read as that hue, at the lightness of the palette (dark
  /// enough on light surfaces, light enough on dark ones).
  static Color iconColor(IconColor icon, {required bool dark}) {
    final (turn, lighter) = iconVariants[icon.variant % iconVariants.length];
    return Color(
      Hct.from(
        (icon.hue + turn) % 360,
        icon.chroma.clamp(40.0, 64.0),
        (dark ? 70.0 : 50.0) + lighter,
      ).toInt(),
    );
  }

  /// Which colour from [accents] (an icon's accents, the most fitting
  /// first) the app [name] gets: the first that is far enough from the
  /// colours of the other apps on screen, in light and dark; the icon's
  /// own accents before their variants. If none is, the farthest.
  static IconColor pickIconColor(String name, List<IconColor> accents) {
    final key = name.toLowerCase();
    double nearest(IconColor candidate) => math.min(
      _distanceToOthers(key, iconColor(candidate, dark: false), dark: false),
      _distanceToOthers(key, iconColor(candidate, dark: true), dark: true),
    );

    IconColor? best;
    var bestDistance = -1.0;
    for (var v = 0; v < iconVariants.length; v++) {
      for (final accent in accents) {
        final candidate = IconColor(accent.hue, accent.chroma, v);
        final d = nearest(candidate);
        if (d >= minDistance) return candidate;
        if (d > bestDistance) (best, bestDistance) = (candidate, d);
      }
    }
    return best!;
  }

  /// Takes the colour of the app [name] from its icon, [png], unless it
  /// already has one from its icon. Apps with a grey icon keep theirs.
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
      final accents = await iconAccents(data.buffer.asUint8List());
      if (accents.isEmpty || slots.iconColorOf(name) != null) return;
      slots.setIconColor(name, pickIconColor(name, accents));
    } on Exception {
      // An icon that can't be read: the app keeps its palette colour.
    }
  }

  /// Forgets which apps were on screen (tests and screenshots).
  static void forgetRecent() => _recent.clear();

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
