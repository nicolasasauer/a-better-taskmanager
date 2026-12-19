import 'dart:math' as math;
import 'dart:typed_data';

import 'package:a_better_taskmanager/src/model/app_color_slots.dart';
import 'package:a_better_taskmanager/src/model/icon_accent.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';

import 'dart:async';

import 'package:a_better_taskmanager/src/ui/process_colors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

void main() {
  test('an app keeps its colour, whatever the case of its name', () {
    final slots = AppColorSlots(slotCount: 10);
    expect(slots.slotOf('chrome.exe'), slots.slotOf('Chrome.EXE'));
  });

  test('a new app takes its preferred slot while it is free', () {
    final slots = AppColorSlots(slotCount: 10);
    expect(
      slots.slotOf('chrome.exe'),
      AppColorSlots.preferredSlot('chrome.exe', 10),
    );
  });

  test('apps seen together get different colours until all are used', () {
    final slots = AppColorSlots(slotCount: 10);
    final names = [
      'MsMpEng.exe',
      'firefox.exe',
      'dwm.exe',
      'Code.exe',
      'explorer.exe',
      'svchost.exe',
      'steam',
      'discord',
      'cargo',
      'rustc',
    ];
    final given = [for (final n in names) slots.slotOf(n)];
    expect(given.toSet().length, 10);
    // The eleventh shares a slot with one other app, not with several.
    final eleventh = slots.slotOf('node');
    expect(given.where((s) => s == eleventh).length, 1);
  });

  test('slots survive a restart and stored junk is ignored', () {
    String? saved;
    final before = AppColorSlots(slotCount: 10, onChanged: (s) => saved = s);
    final a = before.slotOf('a.exe');
    final b = before.slotOf('b.exe');
    final after = AppColorSlots(slotCount: 10, stored: saved);
    expect(after.slotOf('A.EXE'), a);
    expect(after.slotOf('b.exe'), b);

    expect(
      AppColorSlots(slotCount: 10, stored: 'not json').slotOf('x'),
      inInclusiveRange(0, 9),
    );
    expect(
      AppColorSlots(slotCount: 10, stored: '{"x": 99}').slotOf('x'),
      AppColorSlots.preferredSlot('x', 10),
    );
  });

  test('forgets the oldest apps beyond its capacity', () {
    String? saved;
    final slots = AppColorSlots(
      slotCount: 10,
      capacity: 3,
      onChanged: (s) => saved = s,
    );
    for (final n in ['a', 'b', 'c', 'd']) {
      slots.slotOf(n);
    }
    expect(saved, isNot(contains('"a"')));
    expect(saved, contains('"d"'));
  });

  test('light and dark palettes have the same slots', () {
    expect(ProcessColors.light.length, ProcessColors.dark.length);
    expect(ProcessColors.light.toSet().length, ProcessColors.light.length);
  });

  test('sameApp ignores case', () {
    expect(sameApp('Code.exe', 'code.EXE'), isTrue);
    expect(sameApp('code', 'codium'), isFalse);
  });

  test('an icon found after the cache is gone is dropped quietly', () async {
    final source = _SlowIcons();
    final cache = ProcessIconCache(source)..load('a.exe', r'C:\a.exe');
    cache.dispose();
    source.pending.complete(Uint8List(4));
    await pumpEventQueue();
  });

  group('colours from icons', () {
    setUp(() {
      ProcessColors.slots = AppColorSlots(slotCount: 10);
      ProcessColors.forgetRecent();
    });

    double hueOf(int argb) => Hct.fromInt(argb).hue;
    double hueGap(double a, double b) {
      final d = (a - b).abs() % 360;
      return d > 180 ? 360 - d : d;
    }

    test('a one-colour icon gives its hue; a grey one none', () async {
      final blue = await iconAccents(_icon((x, y) => 0xFF1E6FD9));
      expect(blue, isNotEmpty);
      expect(hueGap(blue.first.hue, hueOf(0xFF1E6FD9)), lessThan(5));

      final grey = await iconAccents(_icon((x, y) => 0xFF404040));
      expect(grey, isEmpty);
      // Transparent pixels don't count.
      expect(await iconAccents(_icon((x, y) => 0x00FF0000)), isEmpty);
    });

    test('a small vivid accent beats a large grey area', () async {
      final accents = await iconAccents(
        _icon((x, y) => x > 20 && y > 20 ? 0xFFE8502A : 0xFF2B2B2B),
      );
      expect(hueGap(accents.first.hue, hueOf(0xFFE8502A)), lessThan(5));
    });

    test('a four-colour logo gives several hues, the largest first', () async {
      // Red top, green bottom left, yellow bottom right, blue centre.
      final accents = await iconAccents(
        _icon((x, y) {
          final dx = x - 15.5, dy = y - 15.5;
          final r = math.sqrt(dx * dx + dy * dy);
          if (r > 16) return 0;
          if (r < 6) return 0xFF1A73E8;
          if (dy < 0) return 0xFFDB4437;
          return dx < 0 ? 0xFF0F9D58 : 0xFFF4B400;
        }),
      );
      expect(accents.length, greaterThanOrEqualTo(3));
      expect(hueGap(accents.first.hue, hueOf(0xFFDB4437)), lessThan(8));
    });

    test('an app takes its icon colour in light and dark', () {
      ProcessColors.slots.setIconColor('code.exe', const IconColor(260, 50));
      for (final dark in [false, true]) {
        final c = ProcessColors.forName('Code.exe', dark: dark);
        expect(hueGap(Hct.fromInt(c.toARGB32()).hue, 260), lessThan(3));
      }
      // Darker on light surfaces than on dark ones, so it reads on both.
      final light = Hct.fromInt(
        ProcessColors.forName('code.exe', dark: false).toARGB32(),
      );
      final dark = Hct.fromInt(
        ProcessColors.forName('code.exe', dark: true).toARGB32(),
      );
      expect(light.tone, lessThan(dark.tone));
    });

    test('a second app of the same hue on screen gets a variant apart', () {
      ProcessColors.slots.setIconColor('code.exe', const IconColor(260, 50));
      ProcessColors.forName('code.exe', dark: false); // on screen
      final pick = ProcessColors.pickIconColor('outlook.exe', const [
        IconColor(262, 55),
      ]);
      expect(pick.variant, isNot(0));
      for (final dark in [false, true]) {
        final a = ProcessColors.forName('code.exe', dark: dark);
        final b = ProcessColors.iconColor(pick, dark: dark);
        expect(
          Cam16.fromInt(a.toARGB32()).distance(Cam16.fromInt(b.toARGB32())),
          greaterThanOrEqualTo(ProcessColors.minDistance),
        );
      }
    });

    test("another of the icon's own colours comes before a variant", () {
      ProcessColors.slots.setIconColor('edge.exe', const IconColor(25, 60));
      ProcessColors.forName('edge.exe', dark: false);
      final pick = ProcessColors.pickIconColor('chrome.exe', const [
        IconColor(27, 60), // red, taken
        IconColor(145, 50), // green
      ]);
      expect(pick, const IconColor(145, 50));
    });

    test('an app with no one like it on screen keeps the plain colour', () {
      ProcessColors.forName('firefox.exe', dark: false);
      expect(
        ProcessColors.pickIconColor('code.exe', const [IconColor(260, 50)]),
        const IconColor(260, 50),
      );
    });

    test('icon colours survive a restart; old versions skip them', () {
      String? saved;
      final before = AppColorSlots(slotCount: 10, onChanged: (s) => saved = s);
      before.slotOf('a.exe');
      before.setIconColor('B.exe', const IconColor(123.45, 40, 2));
      final after = AppColorSlots(slotCount: 10, stored: saved);
      expect(after.iconColorOf('b.exe'), const IconColor(123.5, 40, 2));
      expect(after.slotOf('a.exe'), before.slotOf('a.exe'));
      expect(
        AppColorSlots(
          slotCount: 10,
          stored: '{"x": {"h": "no"}}',
        ).iconColorOf('x'),
        isNull,
      );
    });
  });
}

class _SlowIcons implements ProcessIconSource {
  final pending = Completer<Uint8List?>();

  @override
  Future<Uint8List?> icon(String name, String? exePath) => pending.future;
}

/// A 32 × 32 icon whose pixel at (x, y) is [argb] of it.
Uint8List _icon(int Function(int x, int y) argb) {
  final bytes = Uint8List(32 * 32 * 4);
  for (var y = 0; y < 32; y++) {
    for (var x = 0; x < 32; x++) {
      final c = argb(x, y);
      final i = (y * 32 + x) * 4;
      bytes[i] = (c >> 16) & 0xFF;
      bytes[i + 1] = (c >> 8) & 0xFF;
      bytes[i + 2] = c & 0xFF;
      bytes[i + 3] = (c >> 24) & 0xFF;
    }
  }
  return bytes;
}
