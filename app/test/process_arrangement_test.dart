import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

List<int> pids(List list) => [for (final p in list) p.pid as int];

void main() {
  final list = [
    process(1, 'systemd', cpu: 0.1, memory: 10, exe: '/usr/lib/systemd'),
    process(2, 'Chrome', cpu: 12, memory: 900, read: 5),
    process(3, 'code', cpu: 30, memory: 500, write: 100),
    process(4, 'chrome', cpu: 12, memory: 300),
  ];

  test('sorts by CPU descending by default, ties broken by PID', () {
    // 2 and 4 both use 12 %: descending order also reverses the PID
    // tie-breaker, which keeps their relative order stable between updates.
    expect(pids(arrangeProcesses(list)), [3, 4, 2, 1]);
  });

  test('sorts by each column in both directions', () {
    expect(pids(arrangeProcesses(list, sortKey: ProcessSortKey.memory)), [
      2,
      3,
      4,
      1,
    ]);
    expect(
      pids(
        arrangeProcesses(list, sortKey: ProcessSortKey.name, descending: false),
      ),
      [2, 4, 3, 1],
    );
    expect(pids(arrangeProcesses(list, sortKey: ProcessSortKey.disk)), [
      3,
      2,
      4,
      1,
    ]);
    expect(
      pids(
        arrangeProcesses(list, sortKey: ProcessSortKey.pid, descending: false),
      ),
      [1, 2, 3, 4],
    );
  });

  test('filters by name, path or exact PID, case-insensitively', () {
    expect(pids(arrangeProcesses(list, query: 'CHROME')), [4, 2]);
    expect(pids(arrangeProcesses(list, query: '/usr/lib')), [1]);
    expect(pids(arrangeProcesses(list, query: '3')), [3]);
    expect(arrangeProcesses(list, query: 'nothing'), isEmpty);
  });

  test('a frozen order keeps rows in place and appends new processes', () {
    final updated = [
      process(1, 'systemd', cpu: 50), // would now sort first
      process(2, 'Chrome', cpu: 12),
      process(4, 'chrome', cpu: 12),
      process(5, 'new', cpu: 99), // new process
      // pid 3 exited
    ];
    expect(pids(arrangeProcesses(updated, frozenOrder: [3, 2, 4, 1])), [
      2,
      4,
      1,
      5,
    ]);
  });
}
