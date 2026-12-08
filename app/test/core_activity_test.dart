import 'package:a_better_taskmanager/src/model/core_activity.dart';
import 'package:a_better_taskmanager/src/rust/api/process_details.dart';
import 'package:flutter_test/flutter_test.dart';

ThreadCpuSample thread(int id, int cpu, int ticks) =>
    ThreadCpuSample(threadId: id, cpu: cpu, cpuTicks: ticks);

void main() {
  test('shows how much of each core the threads used in between', () {
    final activity = CoreActivity();
    expect(
      activity.update(
        [thread(1, 0, 100), thread(2, 3, 50)],
        4,
        intervalMs: 1000,
      ),
      isNull,
    );
    // One second: thread 1 used half a core on CPU 2, thread 2 a full one.
    final use = activity.update(
      [thread(1, 2, 150), thread(2, 3, 150), thread(3, 1, 0)],
      4,
      intervalMs: 1000,
    )!;
    expect(use, [0, 0, 0.5, 1]);
  });

  test('ignores threads that are new or on unknown CPUs', () {
    final activity = CoreActivity()
      ..update([thread(1, 0, 10)], 2, intervalMs: 1000);
    final use = activity.update(
      [thread(1, 7, 60), thread(2, 0, 900)],
      2,
      intervalMs: 1000,
    )!;
    expect(use, [0, 0]);
  });

  test('converts machine-wide CPU into busy cores', () {
    expect(busyCores(25, 16), 4);
  });
}
