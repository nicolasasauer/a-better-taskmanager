import 'dart:math' as math;
import 'dart:typed_data';

import 'package:a_better_taskmanager/src/model/app_color_slots.dart';
import 'package:a_better_taskmanager/src/model/icon_accent.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';

import 'dart:async';

import 'package:a_better_taskmanager/src/ui/process_colors.dart';
import 'package:flutter/painting.dart';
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

  test('slots stored before icon colours are chosen afresh', () {
    final old = AppColorSlots(slotCount: 10, stored: '{"x": 7, "y": 7}');
    expect(old.hasSlot('x'), isFalse);
    expect(old.slotOf('x'), isNot(old.slotOf('y')));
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

    double distance(Color a, Color b) =>
        Cam16.fromInt(a.toARGB32()).distance(Cam16.fromInt(b.toARGB32()));

    test('a one-colour icon gives exactly its colour; a grey one none', () {
      expect(iconAccents(_icon((x, y) => 0xFF1E6FD9)), [
        const IconColor(0xFF1E6FD9),
      ]);
      expect(iconAccents(_icon((x, y) => 0xFF404040)), isEmpty);
      // Transparent pixels don't count.
      expect(iconAccents(_icon((x, y) => 0x00FF0000)), isEmpty);
    });

    test('a small coloured area beats a large grey one', () {
      expect(
        iconAccents(
          _icon((x, y) => x > 20 && y > 20 ? 0xFFE8502A : 0xFF2B2B2B),
        ),
        [const IconColor(0xFFE8502A)],
      );
    });

    test('a dark tile behind the logo comes after the logo', () {
      final colours = iconAccents(
        _icon((x, y) => x > 22 && y > 22 ? 0xFFE8502A : 0xFF121629),
      );
      expect(colours.map((c) => c.argb), [0xFFE8502A, 0xFF121629]);
    });

    test("a muted tile's lighter edge still comes after the logo", () {
      final colours = iconAccents(
        _icon(
          (x, y) => x > 24 && y > 24
              ? 0xFFE7A20B
              : y < 12
              ? 0xFF3C435F
              : 0xFF121629,
        ),
      );
      expect(colours.first, const IconColor(0xFFE7A20B));
    });

    test('shades of one area count as one colour, the most frequent', () {
      final colours = iconAccents(
        _icon((x, y) => x == 0 ? 0xFF1F78D3 : 0xFF1E6FD9),
      );
      expect(colours, [const IconColor(0xFF1E6FD9)]);
    });

    test('a four-colour logo gives its colours, largest first', () {
      // Red top, green bottom left, yellow bottom right, blue centre.
      final colours = iconAccents(
        _icon((x, y) {
          final dx = x - 15.5, dy = y - 15.5;
          final r = math.sqrt(dx * dx + dy * dy);
          if (r > 16) return 0;
          if (r < 6) return 0xFF1A73E8;
          if (dy < 0) return 0xFFDB4437;
          return dx < 0 ? 0xFF0F9D58 : 0xFFF4B400;
        }),
      );
      expect(colours.first, const IconColor(0xFFDB4437));
      expect(colours.map((c) => c.argb).toSet(), {
        0xFFDB4437,
        0xFF0F9D58,
        0xFFF4B400,
        0xFF1A73E8,
      });
    });

    test('drawn exactly as in the icon where the contrast allows', () {
      ProcessColors.slots.setIconColor('code.exe', const IconColor(0xFF1F7AD1));
      for (final dark in [false, true]) {
        expect(
          ProcessColors.forName('Code.exe', dark: dark),
          const Color(0xFF1F7AD1),
        );
      }
    });

    test('too light on white or too dark on black: just enough darker '
        'or lighter, same hue', () {
      const yellow = IconColor(0xFFFFE14D);
      final onWhite = ProcessColors.iconColor(yellow, dark: false);
      expect(onWhite, isNot(const Color(0xFFFFE14D)));
      expect(
        Contrast.ratioOfTones(Hct.fromInt(onWhite.toARGB32()).tone, 100),
        greaterThanOrEqualTo(ProcessColors.minContrast),
      );
      expect(
        (Hct.fromInt(onWhite.toARGB32()).hue - Hct.fromInt(yellow.argb).hue)
            .abs(),
        lessThan(4),
      );
      expect(
        ProcessColors.iconColor(yellow, dark: true),
        const Color(0xFFFFE14D),
      );
    });

    test("another of the icon's own colours comes before a shade", () {
      ProcessColors.slots.setIconColor('edge.exe', const IconColor(0xFFDB4437));
      ProcessColors.forName('edge.exe', dark: false);
      final pick = ProcessColors.pickIconColor('chrome.exe', const [
        IconColor(0xFFD9473A), // red, taken
        IconColor(0xFF0F9D58), // green
      ]);
      expect(pick, const IconColor(0xFF0F9D58));
    });

    test('with no other colour of its own, a shade apart', () {
      ProcessColors.slots.setIconColor('code.exe', const IconColor(0xFF1F7AD1));
      ProcessColors.forName('code.exe', dark: false);
      final pick = ProcessColors.pickIconColor('outlook.exe', const [
        IconColor(0xFF2177CF),
      ]);
      expect(pick.variant, isNot(0));
      for (final dark in [false, true]) {
        expect(
          distance(
            ProcessColors.forName('code.exe', dark: dark),
            ProcessColors.iconColor(pick, dark: dark),
          ),
          greaterThanOrEqualTo(ProcessColors.minDistance),
        );
      }
    });

    test('in the first seconds after the start colours may settle once', () {
      ProcessColors.forgetRecent(
        settled: DateTime.now().add(const Duration(seconds: 15)),
      );
      ProcessColors.forName('c.exe', dark: false);
      ProcessColors.takeIconColours('c.exe', const [
        IconColor(0xFF0F9D58),
      ], now: DateTime.now().add(const Duration(seconds: 10)));
      expect(
        ProcessColors.forName('c.exe', dark: false),
        const Color(0xFF0F9D58),
      );
    });

    test('while colours settle, a palette colour makes way for an icon', () {
      ProcessColors.forgetRecent(
        settled: DateTime.now().add(const Duration(seconds: 15)),
      );
      // qemu has no icon colour: it gets a palette colour first.
      final before = ProcessColors.forName('qemu.exe', dark: false);
      final icon = IconColor(before.toARGB32());
      ProcessColors.forName('glasstask.exe', dark: false);
      ProcessColors.takeIconColours('glasstask.exe', [icon]);
      // The icon keeps its own colour; qemu takes another.
      expect(ProcessColors.slots.iconColorOf('glasstask.exe'), icon);
      final after = ProcessColors.forName('qemu.exe', dark: false);
      expect(
        distance(after, Color(icon.argb)),
        greaterThanOrEqualTo(ProcessColors.minDistance),
      );
    });

    test('an app never changes colour while it is shown', () {
      // Shown in its palette colour, icon read at once: takes the icon's.
      final paletteA = ProcessColors.forName('a.exe', dark: false);
      ProcessColors.takeIconColours('a.exe', const [IconColor(0xFF0F9D58)]);
      expect(
        ProcessColors.forName('a.exe', dark: false),
        const Color(0xFF0F9D58),
      );
      expect(paletteA, isNot(const Color(0xFF0F9D58)));

      // Icon read only after the app has been on screen a while: it keeps
      // its palette colour until the next start, then has the icon's.
      final paletteB = ProcessColors.forName('b.exe', dark: false);
      ProcessColors.takeIconColours('b.exe', const [
        IconColor(0xFFF4B400),
      ], now: DateTime.now().add(const Duration(minutes: 1)));
      expect(ProcessColors.forName('b.exe', dark: false), paletteB);
      ProcessColors.forgetRecent(); // a new start
      expect(ProcessColors.forName('b.exe', dark: false), isNot(paletteB));
      expect(ProcessColors.slots.iconColorOf('b.exe')?.argb, 0xFFF4B400);
    });

    test('an app with no one like it on screen keeps the plain colour', () {
      ProcessColors.forName('firefox.exe', dark: false);
      expect(
        ProcessColors.pickIconColor('code.exe', const [IconColor(0xFF1F7AD1)]),
        const IconColor(0xFF1F7AD1),
      );
    });

    test('icon colours survive a restart; damaged entries are skipped', () {
      String? saved;
      final before = AppColorSlots(slotCount: 10, onChanged: (s) => saved = s);
      before.slotOf('a.exe');
      before.setIconColor('B.exe', const IconColor(0xFF12AB34, 2));
      expect(saved, contains('#12ab34'));
      final after = AppColorSlots(slotCount: 10, stored: saved);
      expect(after.iconColorOf('b.exe'), const IconColor(0xFF12AB34, 2));
      expect(after.slotOf('a.exe'), before.slotOf('a.exe'));
      expect(
        AppColorSlots(
          slotCount: 10,
          stored: '{"x": {"rgb": "blue", "v": 0}, "_format": 6}',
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
