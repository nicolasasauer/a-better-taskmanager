import 'dart:async';

import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/memory_pressure.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('keeps chart history and the latest process list', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    var notified = 0;
    var processUpdates = 0;
    controller.addListener(() => notified++);
    controller.processes.addListener(() => processUpdates++);

    stream
      ..add(sample(t: 1000, cpu: 10, processes: [process(1, 'a')]))
      ..add(sample(t: 1100, cpu: 30))
      ..add(sample(t: 1200, cpu: 50, processes: [process(2, 'b')]));
    await pumpEventQueue();

    expect(notified, 3);
    expect(processUpdates, 2);
    expect(controller.cpu.map((p) => p.value), [10, 30, 50]);
    expect(controller.memory.last.value, 25);
    expect(controller.processes.value!.single.name, 'b');
    expect(controller.latest!.timestampMs, 1200);
    expect(controller.processHistory.length, 2);
    expect(controller.disk.map((p) => p.timestampMs), [1000, 1200]);

    controller.dispose();
    await stream.close();
  });

  test('drops samples older than the window', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(
      stream.stream,
      retention: const Duration(seconds: 1),
    );
    stream
      ..add(sample(t: 0))
      ..add(sample(t: 500))
      ..add(sample(t: 1500));
    await pumpEventQueue();
    expect(controller.samples.map((s) => s.timestampMs), [500, 1500]);
    controller.dispose();
    await stream.close();
  });

  test('events from outside the samples are shown and kept', () {
    final kept = <MonitorEvent>[];
    final controller = MonitorController(
      const Stream.empty(),
      onEvents: kept.addAll,
    );
    addTearDown(controller.dispose);
    var notified = 0;
    controller.addListener(() => notified++);
    final now = DateTime.now().millisecondsSinceEpoch;
    final e = MonitorEvent(now, EventKind.bigFile, path: '/a.iso', bytes: 1);
    controller.addEvents([e]);
    expect(controller.events, [e]);
    expect(kept, [e]);
    expect(notified, 1);
    controller.addEvents(const []);
    expect(notified, 1);
  });

  test('records stream errors', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream.addError(StateError('boom'));
    await pumpEventQueue();
    expect(controller.error, isA<StateError>());
    controller.dispose();
    await stream.close();
  });

  test('tracks paging and classifies memory pressure', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    const mb = 1 << 20;
    const gb = 1 << 30;

    stream.add(sample(t: 0, used: 4 * gb, paging: paging(pageOut: 0)));
    await pumpEventQueue();
    expect(controller.memoryPressure, MemoryPressure.relaxed);

    // Low memory and steady paging out: swapping.
    for (var t = 1000; t <= 5000; t += 1000) {
      stream
        ..add(
          sample(
            t: t,
            used: 15 * gb,
            paging: paging(pageIn: mb, pageOut: 8 * mb),
          ),
        )
        ..add(sample(t: t + 500, used: 15 * gb)); // no paging reading
    }
    await pumpEventQueue();
    expect(controller.memoryPressure, MemoryPressure.swapping);
    expect(controller.paging, hasLength(6));
    expect(controller.pagingChart.last.value, 9 * mb);
    expect(controller.pagingAt(2400)!.timestampMs, 2000);
    expect(controller.latest!.paging, isNull);
    expect(
      controller.samples.firstWhere((s) => s.timestampMs == 1000).paging,
      isNotNull,
      reason: 'the history keeps paging readings',
    );

    // Paging has stopped for longer than the averaging span: only tight.
    for (var t = 6000; t <= 12000; t += 1000) {
      stream.add(sample(t: t, used: 15 * gb, paging: paging(pageOut: 0)));
    }
    await pumpEventQueue();
    expect(controller.memoryPressure, MemoryPressure.tight);

    controller.dispose();
    await stream.close();
  });

  test('platforms without paging rates keep the chart empty', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream.add(sample(t: 0, paging: paging(pageIn: null, pageOut: null)));
    await pumpEventQueue();
    expect(controller.latestPaging, isNotNull);
    expect(controller.paging, isEmpty);
    controller.dispose();
    await stream.close();
  });

  test('tracks network and drive activity', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream
      ..add(
        sample(
          t: 1000,
          networks: [adapter('eth0', down: 300, up: 30)],
          drives: [drive('sda', active: 20), drive('sdb', active: 80)],
        ),
      )
      ..add(sample(t: 1100))
      ..add(
        sample(
          t: 2000,
          networks: [adapter('eth0', down: 10, up: 0)],
          drives: [drive('sda', active: 5)],
        ),
      );
    await pumpEventQueue();
    expect(controller.networkChart.map((p) => p.value), [330, 10]);
    expect(controller.driveChart.map((p) => p.value), [80, 5]);
    expect(controller.driveAt(1200)!.busiest!.name, 'sdb');
    expect(controller.networkAt(1900)!.receivedBytesPerSec, 10);
    expect(controller.latestDrives!.single.name, 'sda');
    expect(
      controller.samples.first.drives,
      isNotNull,
      reason: 'the history keeps device readings',
    );
    controller.dispose();
    await stream.close();
  });

  test('tracks the busiest GPU', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream
      ..add(
        sample(
          t: 1000,
          gpus: [
            gpu('a', engines: {GpuEngineType.graphics: 30}),
            gpu('b', engines: {GpuEngineType.copy: 60}),
          ],
        ),
      )
      ..add(sample(t: 1100))
      // A GPU without usage data adds no point, so the chart has no gap
      // that looks like 0 %.
      ..add(sample(t: 2000, gpus: [gpu('silent')]));
    await pumpEventQueue();
    expect(controller.gpuChart.map((p) => p.value), [60]);
    expect(controller.gpuAt(1500)!.busiest!.name, 'b');
    expect(controller.latestGpus!.single.name, 'silent');
    expect(controller.samples.first.gpus, isNotNull);
    controller.dispose();
    await stream.close();
  });

  test('collects events and drops them with the history', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(
      stream.stream,
      retention: const Duration(minutes: 1),
    );
    stream
      ..add(sample(t: 0, processes: [process(1, 'idle')]))
      ..add(
        sample(
          t: 1000,
          processes: [process(1, 'idle'), process(2, 'app', cpu: 50)],
        ),
      )
      ..add(sample(t: 2000, processes: [process(1, 'idle')]));
    await pumpEventQueue();
    expect(controller.events.map((e) => (e.timestampMs, e.process)), [
      (1000, 'app'),
      (2000, 'app'),
    ]);

    stream.add(sample(t: 61500, processes: [process(1, 'idle')]));
    await pumpEventQueue();
    expect(controller.events.map((e) => e.timestampMs), [2000]);
    controller.dispose();
    await stream.close();
  });

  test('keeps charting after the clock is set back', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream
      ..add(sample(t: 600000, cpu: 10, processes: [process(1, 'a')]))
      ..add(sample(t: 601000, cpu: 20, processes: [process(1, 'a')]))
      // Set back by five minutes (a manual change, an NTP step).
      ..add(sample(t: 300000, cpu: 99, processes: [process(2, 'b')]))
      ..add(sample(t: 301000, cpu: 98, processes: [process(2, 'b')]));
    await pumpEventQueue();

    expect(controller.latest!.cpuTotal, 98);
    expect(controller.cpu.map((p) => p.value), [99, 98]);
    expect(controller.processHistory.length, 2);
    expect(controller.processes.value!.single.name, 'b');

    controller.dispose();
    await stream.close();
  });

  test('a small step back (jitter) keeps the history', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream
      ..add(sample(t: 10000, cpu: 10))
      ..add(sample(t: 10100, cpu: 20))
      ..add(sample(t: 10050, cpu: 30));
    await pumpEventQueue();
    expect(controller.cpu.map((p) => p.value), [10, 20]);
    controller.dispose();
    await stream.close();
  });
}
