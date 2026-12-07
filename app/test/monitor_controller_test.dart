import 'dart:async';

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

  test('records stream errors', () async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    stream.addError(StateError('boom'));
    await pumpEventQueue();
    expect(controller.error, isA<StateError>());
    controller.dispose();
    await stream.close();
  });
}
