import 'dart:io';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defaults when nothing is stored', () {
    final s = AppSettings.inMemory();
    expect(s.sampleInterval, isNull);
    expect(s.chartRange, isNull);
    expect(s.processView, ProcessView.apps);
    expect(s.sortKey, ProcessSortKey.cpu);
    expect(s.sortDescending, isTrue);
  });

  test('stores and reads back every setting', () {
    final store = MemorySettingsStore();
    AppSettings(store)
      ..sampleInterval = const Duration(milliseconds: 500)
      ..chartRange = const Duration(minutes: 5)
      ..processView = ProcessView.tree
      ..sortKey = ProcessSortKey.memory
      ..sortDescending = false;
    final s = AppSettings(store);
    expect(s.sampleInterval, const Duration(milliseconds: 500));
    expect(s.chartRange, const Duration(minutes: 5));
    expect(s.processView, ProcessView.tree);
    expect(s.sortKey, ProcessSortKey.memory);
    expect(s.sortDescending, isFalse);
  });

  test('falls back to defaults for invalid stored values', () {
    final s = AppSettings(
      MemorySettingsStore({
        'sampleIntervalMs': 'fast',
        'chartRangeMinutes': '-3',
        'processView': 'galaxy',
        'processSortKey': '',
      }),
    );
    expect(s.sampleInterval, isNull);
    expect(s.chartRange, isNull);
    expect(s.processView, ProcessView.apps);
    expect(s.sortKey, ProcessSortKey.cpu);
  });

  test('notifies only on real changes', () {
    final s = AppSettings.inMemory();
    var calls = 0;
    s.addListener(() => calls++);
    s.processView = ProcessView.apps;
    s.processView = ProcessView.apps;
    expect(calls, 1);
  });

  group('loading', () {
    test(
      'a damaged settings file is set aside instead of stopping the app',
      () async {
        var opened = 0;
        var setAside = 0;
        final good = MemorySettingsStore({'processView': 'tree'});
        final s = await AppSettings.loadFrom(
          open: () async {
            opened++;
            // Like shared_preferences on a truncated JSON file.
            if (setAside == 0) throw const FormatException('Unexpected end');
            return good;
          },
          setAside: () async => setAside++,
        );
        expect(opened, 2);
        expect(setAside, 1);
        expect(s.processView, ProcessView.tree);
      },
    );

    test('falls back to settings kept in memory when nothing helps', () async {
      final s = await AppSettings.loadFrom(
        open: () async => throw const FileSystemException('read-only'),
        setAside: () async => throw const FileSystemException('read-only'),
      );
      expect(s.processView, ProcessView.apps);
      s.processView = ProcessView.tree;
      expect(
        s.processView,
        ProcessView.tree,
        reason: 'choices still work this run',
      );
    });
  });
}
