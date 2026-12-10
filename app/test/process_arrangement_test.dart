import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

List<String> keys(List<ProcessRow> rows) => [for (final r in rows) r.key];
List<int?> pids(List<ProcessRow> rows) => [for (final r in rows) r.pid];

void main() {
  group('list view', () {
    final list = [
      process(1, 'systemd', cpu: 0.1, memory: 10, exe: '/usr/lib/systemd'),
      process(2, 'Chrome', cpu: 12, memory: 900, read: 5),
      process(3, 'code', cpu: 30, memory: 500, write: 100),
      process(4, 'chrome', cpu: 12, memory: 300),
    ];

    test('sorts by CPU descending by default, ties broken by PID', () {
      // 2 and 4 both use 12 %: descending order also reverses the PID
      // tie-breaker, which keeps their relative order stable between updates.
      expect(pids(buildProcessRows(list)), [3, 4, 2, 1]);
    });

    test('sorts by each column in both directions', () {
      List<int?> sorted(ProcessSortKey key, {bool descending = true}) =>
          pids(buildProcessRows(list, sortKey: key, descending: descending));
      expect(sorted(ProcessSortKey.memory), [2, 3, 4, 1]);
      expect(sorted(ProcessSortKey.name, descending: false), [2, 4, 3, 1]);
      expect(sorted(ProcessSortKey.disk), [3, 2, 4, 1]);
      expect(sorted(ProcessSortKey.pid, descending: false), [1, 2, 3, 4]);
    });

    test('filters by name, path or exact PID, case-insensitively', () {
      expect(pids(buildProcessRows(list, query: 'CHROME')), [4, 2]);
      expect(pids(buildProcessRows(list, query: '/usr/lib')), [1]);
      expect(pids(buildProcessRows(list, query: '3')), [3]);
      expect(buildProcessRows(list, query: 'nothing'), isEmpty);
    });

    test('a frozen order keeps rows in place and appends new processes', () {
      final updated = [
        process(1, 'systemd', cpu: 50), // would now sort first
        process(2, 'Chrome', cpu: 12),
        process(4, 'chrome', cpu: 12),
        process(5, 'new', cpu: 99), // new process
        // pid 3 exited
      ];
      final rows = buildProcessRows(
        updated,
        frozenOrder: ['p:3', 'p:2', 'p:4', 'p:1'],
      );
      expect(pids(rows), [2, 4, 1, 5]);
    });
  });

  group('tree view', () {
    final tree = [
      process(1, 'init', cpu: 1),
      process(10, 'shell', parent: 1, start: 5, cpu: 2),
      process(11, 'build', parent: 10, start: 6, cpu: 40),
      process(12, 'editor', parent: 10, start: 7, cpu: 5),
      process(20, 'daemon', parent: 1, start: 3, cpu: 9),
      // Parent 99 is gone: shown at the top level.
      process(30, 'orphan', parent: 99, start: 8, cpu: 0),
      // PID 1 was reused by a process that started after this one:
      // not its real parent.
      process(40, 'old', parent: 1, start: -1, cpu: 0.5),
    ];

    test('nests children under parents, siblings sorted', () {
      final rows = buildProcessRows(tree, view: ProcessView.tree);
      expect(pids(rows), [1, 20, 10, 11, 12, 40, 30]);
      expect([for (final r in rows) r.depth], [0, 1, 1, 2, 2, 0, 0]);
      expect(rows.first.childCount, 2);
      expect(rows.first.expanded, isTrue);
    });

    test('collapsed nodes hide their subtree', () {
      final rows = buildProcessRows(
        tree,
        view: ProcessView.tree,
        collapsed: {'p:10'},
      );
      expect(pids(rows), [1, 20, 10, 40, 30]);
      expect(rows[2].expanded, isFalse);
      expect(rows[2].childCount, 2);
    });

    test('a search keeps the ancestors of matches', () {
      final rows = buildProcessRows(
        tree,
        view: ProcessView.tree,
        query: 'edit',
      );
      expect(pids(rows), [1, 10, 12]);
    });

    test('survives a parent cycle', () {
      final cycle = [process(1, 'a', parent: 2), process(2, 'b', parent: 1)];
      final rows = buildProcessRows(cycle, view: ProcessView.tree);
      expect(pids(rows).toSet(), {1, 2});
    });
  });

  group('apps view', () {
    final apps = [
      process(1, 'chrome', exe: '/opt/chrome', cpu: 10, memory: 100),
      process(2, 'chrome', exe: '/opt/chrome', cpu: 5, memory: 300, gpu: 2),
      process(3, 'chrome', exe: '/opt/chrome', cpu: 1, memory: 50),
      process(4, 'code', exe: '/usr/bin/code', cpu: 12, memory: 200),
    ];

    test('combines processes of the same executable', () {
      final rows = buildProcessRows(apps, view: ProcessView.apps);
      expect(keys(rows), ['a:/opt/chrome', 'p:4']);
      final chrome = rows.first;
      expect(chrome.isGroup, isTrue);
      expect(chrome.childCount, 3);
      expect(chrome.cpuPercent, 16);
      expect(chrome.memoryBytes, 450);
      expect(chrome.gpuPercent, 2);
      expect(chrome.expanded, isFalse);
    });

    test('an expanded group lists its members, sorted', () {
      final rows = buildProcessRows(
        apps,
        view: ProcessView.apps,
        expandedGroups: {'a:/opt/chrome'},
      );
      expect(keys(rows), ['a:/opt/chrome', 'p:1', 'p:2', 'p:3', 'p:4']);
      expect(rows[1].depth, 1);
    });

    test('a frozen order also applies to groups', () {
      final rows = buildProcessRows(
        apps,
        view: ProcessView.apps,
        frozenOrder: ['p:4', 'a:/opt/chrome'],
      );
      expect(keys(rows), ['p:4', 'a:/opt/chrome']);
    });

    test('a frozen row stays put when its app gains a process', () {
      final before = [
        process(1, 'a', cpu: 50),
        process(2, 'b', cpu: 10),
        process(3, 'c', cpu: 5),
      ];
      final frozen = keys(buildProcessRows(before, view: ProcessView.apps));
      expect(frozen, ['p:1', 'p:2', 'p:3']);
      final rows = buildProcessRows(
        [...before, process(4, 'a')],
        view: ProcessView.apps,
        frozenOrder: frozen,
      );
      expect(rows.map((r) => r.label), ['a', 'b', 'c']);
    });

    test('a frozen group stays put when its app is down to one process', () {
      final before = [
        process(1, 'a', cpu: 50),
        process(4, 'a', cpu: 1),
        process(2, 'b', cpu: 10),
      ];
      final frozen = keys(buildProcessRows(before, view: ProcessView.apps));
      expect(frozen, ['a:a', 'p:2']);
      final rows = buildProcessRows(
        [process(1, 'a', cpu: 0), process(2, 'b', cpu: 10)],
        view: ProcessView.apps,
        frozenOrder: frozen,
      );
      expect(rows.map((r) => r.label), ['a', 'b']);
    });
  });
}
