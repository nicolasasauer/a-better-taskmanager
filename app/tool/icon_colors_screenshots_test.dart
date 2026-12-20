// Renders the overview and the process list with apps drawn in the colours
// of their icons, for review, in English and German, light and dark.
//
//   cd app && flutter test tool/icon_colors_screenshots_test.dart --update-goldens
//
// The icons are plain stand-ins (a blue tile, an orange disc, a yellow
// folder, a grey gear …), so the pictures carry no third-party logos; three
// of them are blue, as so many program icons are, to show how they are
// kept apart. The pictures land in app/build/design-review/<tag>/
// icon-colors/ (tag as in design_review_test.dart). Needs the Rust core
// (`cargo build -p tm_bridge`).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:a_better_taskmanager/src/model/app_color_slots.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';
import 'package:a_better_taskmanager/src/ui/process_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('../build/design-review/$_tag/icon-colors/$name.png'),
);

typedef _Painter = int Function(double x, double y);

/// Stand-in icons of the demo's programs, by name: what each pixel is, at
/// (x, y) from -1 to 1. Programs left out have none.
final Map<String, _Painter> _standIns = {
  // An orange disc with a purple corner.
  'firefox.exe': (x, y) {
    final r = math.sqrt(x * x + y * y);
    if (r > 0.95) return 0;
    return x < -0.2 && y > 0.2 ? 0xFF7B3FC4 : 0xFFF2742B;
  },
  // A blue tile with a white bracket.
  'Code.exe': (x, y) {
    if (x.abs() > 0.85 || y.abs() > 0.85) return 0;
    return (x > 0.2 && x < 0.45 && y.abs() < 0.5) ? 0xFFFFFFFF : 0xFF1F7AD1;
  },
  // A blue cloud.
  'OneDrive.exe': (x, y) {
    final inCloud =
        (y > -0.05 && y < 0.5 && x.abs() < 0.85) ||
        math.sqrt(math.pow(x + 0.3, 2) + math.pow(y + 0.05, 2)) < 0.4 ||
        math.sqrt(math.pow(x - 0.2, 2) + math.pow(y + 0.2, 2)) < 0.5;
    return inCloud ? 0xFF2C8FE0 : 0;
  },
  // A blue shield.
  'MsMpEng.exe': (x, y) =>
      y < -0.85 || x.abs() > 0.75 - math.max(0, y) * 0.75 ? 0 : 0xFF2464C8,
  // A yellow folder.
  'explorer.exe': (x, y) {
    if (x.abs() > 0.9 || y < -0.6 || y > 0.75) return 0;
    if (y < -0.4 && x > 0) return 0;
    return y < -0.2 ? 0xFFE0A800 : 0xFFF7C948;
  },
  // A brown crate with an orange band.
  'cargo.exe': (x, y) {
    if (x.abs() > 0.8 || y.abs() > 0.8) return 0;
    return y.abs() < 0.15 ? 0xFFE8862A : 0xFF8A5A33;
  },
  // A grey gear: no accent, the palette colour stays.
  'rustc.exe': (x, y) {
    final r = math.sqrt(x * x + y * y);
    final teeth = 0.75 + 0.15 * (math.sin(8 * math.atan2(y, x)) > 0 ? 1 : 0);
    return r > teeth || r < 0.3 ? 0 : 0xFF5A5A5A;
  },
  'svchost.exe': (x, y) {
    final r = math.sqrt(x * x + y * y);
    return r > 0.85 || r < 0.35 ? 0 : 0xFF7A7F87;
  },
};

class _StandInIcons implements ProcessIconSource {
  _StandInIcons(this.png);

  final Map<String, Uint8List> png;

  @override
  Future<Uint8List?> icon(String name, String? exePath) async {
    if (name == 'glasstask.exe') {
      return File('assets/icon/app_icon.png').readAsBytesSync();
    }
    return png[name];
  }
}

Future<Uint8List> _encode(_Painter paint) async {
  const size = 32;
  final rgba = Uint8List(size * size * 4);
  for (var py = 0; py < size; py++) {
    for (var px = 0; px < size; px++) {
      final c = paint((px + 0.5) / size * 2 - 1, (py + 0.5) / size * 2 - 1);
      final i = (py * size + px) * 4;
      rgba
        ..[i] = (c >> 16) & 0xFF
        ..[i + 1] = (c >> 8) & 0xFF
        ..[i + 2] = c & 0xFF
        ..[i + 3] = (c >> 24) & 0xFF;
    }
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    size,
    size,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  final image = await done.future;
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  for (final (lang, brightness) in [
    ('en', Brightness.light),
    ('de', Brightness.dark),
  ]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    final prefix = '$lang-$theme';
    testWidgets(prefix, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        ProcessColors.slots = AppColorSlots(
          slotCount: ProcessColors.light.length,
        );
        ProcessColors.forgetRecent();
        final png = <String, Uint8List>{};
        await tester.runAsync(() async {
          for (final MapEntry(:key, :value) in _standIns.entries) {
            png[key] = await _encode(value);
          }
          // As the app does while it runs: the biggest apps first, each on
          // screen by the time the next one's icon is read.
          for (final name in [
            'firefox.exe',
            'Code.exe',
            'MsMpEng.exe',
            'OneDrive.exe',
            'explorer.exe',
            'cargo.exe',
            'rustc.exe',
            'svchost.exe',
            'glasstask.exe',
          ]) {
            final bytes = name == 'glasstask.exe'
                ? File('assets/icon/app_icon.png').readAsBytesSync()
                : png[name]!;
            await ProcessColors.learnIcon(name, bytes);
            ProcessColors.forName(name, dark: false);
          }
        });
        final stream = await pumpDemo(
          tester,
          brightness: brightness,
          size: const Size(1440, 900),
          locale: Locale(lang),
          sources: DemoSources(),
          icons: _StandInIcons(png),
        );
        await _snap('overview-$prefix');
        await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
        });
        await tester.pumpAndSettle();
        await _snap('processes-$prefix');
        await stream.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
