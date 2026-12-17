import 'package:material_ui/material_ui.dart';

import '../model/app_color_slots.dart';

/// Fixed colours for apps: the same program has the same colour in every
/// chart, list and tooltip, and keeps it across restarts.
///
/// The colour follows the program's name (case-insensitive), so all
/// processes of one app share it; see [AppColorSlots] for how a new app
/// gets one. Colour is never the only signal: the name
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
  static Color forName(String name, {required bool dark}) =>
      (dark ? ProcessColors.dark : light)[slotOf(name)];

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
