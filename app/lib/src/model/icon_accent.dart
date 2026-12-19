import 'dart:typed_data';

import 'package:material_color_utilities/material_color_utilities.dart';

import 'app_color_slots.dart';

/// Below this chroma (HCT) a colour reads as grey: an icon whose colours
/// are all below it (a black terminal, a grey gear) has no colour of its
/// own, and the app keeps its palette colour.
const minAccentChroma = 16.0;

/// Shades closer than this (CAM16-UCS ΔE) count as one colour of the icon:
/// the edges and gradients of one coloured area.
const _sameColour = 6.0;

/// A colour that covers less of the icon's coloured pixels than this is
/// a detail, not a colour of the icon.
const _minShare = 0.04;

/// The colours of an icon, the one covering most of it first: at most
/// [desired], each clearly different from the others, each exactly as it
/// is in the icon (the pixel value that occurs most often in its area, not
/// a blend).
///
/// [rgba] holds the icon's pixels, 8 bits per channel, alpha not
/// premultiplied. Transparent edges and grey pixels (white, black, greys)
/// don't count, so a small coloured logo on a grey tile gives the logo's
/// colour. Shades of one area (anti-aliasing, a gradient) are counted
/// together, so a four-colour logo gives its four colours, largest first.
/// Very dark and very light colours (a tile behind the logo) come after
/// the others.
List<IconColor> iconAccents(Uint8List rgba, {int desired = 4}) {
  final counts = <int, int>{};
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final argb =
        0xFF000000 | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
    counts[argb] = (counts[argb] ?? 0) + 1;
  }
  final coloured = [
    for (final MapEntry(:key, :value) in counts.entries)
      if (Hct.fromInt(key).chroma >= minAccentChroma) (key, value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final total = coloured.fold(0, (sum, c) => sum + c.$2);
  if (total == 0) return const [];
  // Each area's most frequent pixel stands for it; the rest join the
  // nearest area they look like.
  final areas = <(int argb, Cam16 cam, int count)>[];
  for (final (argb, count) in coloured) {
    final cam = Cam16.fromInt(argb);
    var joined = false;
    for (var a = 0; a < areas.length; a++) {
      if (areas[a].$2.distance(cam) < _sameColour) {
        areas[a] = (areas[a].$1, areas[a].$2, areas[a].$3 + count);
        joined = true;
        break;
      }
    }
    if (!joined) areas.add((argb, cam, count));
  }
  // Very dark and very light areas (tone below 25 or above 90, or muted
  // and below 40 or above 80) are mostly
  // a tile or frame behind the logo (GlassTask's bars on a dark navy
  // square): the logo's own colours come
  // first, by share; those after them.
  bool backdrop(int argb) {
    final hct = Hct.fromInt(argb);
    if (hct.tone < 25 || hct.tone > 90) return true;
    // A muted dark or light shade: the tile's gradient or glass edge.
    return hct.chroma < 30 && (hct.tone < 40 || hct.tone > 80);
  }

  areas.sort((a, b) {
    final byBackdrop = (backdrop(a.$1) ? 1 : 0) - (backdrop(b.$1) ? 1 : 0);
    return byBackdrop != 0 ? byBackdrop : b.$3.compareTo(a.$3);
  });
  return [
    for (final (argb, _, count) in areas.take(desired))
      if (count / total >= _minShare) IconColor(argb),
  ];
}
