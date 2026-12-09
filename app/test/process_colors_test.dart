import 'package:a_better_taskmanager/src/model/app_color_slots.dart';
import 'package:a_better_taskmanager/src/ui/process_colors.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
