import 'dart:typed_data';

import 'package:material_color_utilities/material_color_utilities.dart';

import 'app_color_slots.dart';

/// Below this chroma (HCT) a colour reads as grey: an icon whose colours
/// are all below it (a black terminal, a grey gear) has no accent, and the
/// app keeps its palette colour.
const minAccentChroma = 16.0;

/// The accent colours of an icon, the most fitting first: at most
/// [desired], each a different hue.
///
/// [rgba] holds the icon's pixels, 8 bits per channel, alpha not
/// premultiplied. This is how Android picks theme colours from a wallpaper
/// (Material Color Utilities): the opaque pixels are quantised to a few
/// colours (Wu, then k-means in L*a*b*), and the colours are scored by how
/// much of the icon has their hue and how colourful they are, so a small
/// vivid accent beats a large grey area. Of a four-colour logo, the colour
/// that covers most of it and is vivid comes first; the others follow as
/// other hues to fall back on.
Future<List<IconColor>> iconAccents(Uint8List rgba, {int desired = 3}) async {
  final pixels = <int>[];
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    // Edges blended into the background tell nothing about the colour.
    if (rgba[i + 3] < 128) continue;
    pixels.add(0xFF000000 | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2]);
  }
  if (pixels.isEmpty) return const [];
  final quantized = await QuantizerCelebi().quantize(pixels, 32);
  // Transparent: no colour of the icon can be mistaken for it.
  const none = 0x00000000;
  final ranked = Score.score(
    quantized.colorToCount,
    desired: desired,
    fallbackColorARGB: none,
  );
  return [
    for (final argb in ranked)
      if (argb != none)
        if (Hct.fromInt(argb) case final hct when hct.chroma >= minAccentChroma)
          IconColor(hct.hue, hct.chroma),
  ];
}
