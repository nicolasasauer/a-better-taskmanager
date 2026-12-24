import 'package:a_better_taskmanager/src/model/devices.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('network point sums all adapters', () {
    final p = NetworkPoint.of(5, [
      adapter('eth0', down: 100, up: 10),
      adapter('wlan0', down: 50, up: 5),
    ]);
    expect(p.receivedBytesPerSec, 150);
    expect(p.sentBytesPerSec, 15);
    expect(p.totalBytesPerSec, 165);
  });

  test('GPU usage is that of the busiest engine and GPU', () {
    final igpu = gpu(
      'iGPU',
      engines: {GpuEngineType.graphics: 5, GpuEngineType.videoDecode: 40},
    );
    final dgpu = gpu('dGPU', engines: {GpuEngineType.graphics: 80});
    final silent = gpu('NVIDIA (no data)');
    expect(gpuUsage(igpu), 40);
    expect(busiestEngine(igpu)!.engine, GpuEngineType.videoDecode);
    expect(gpuUsage(silent), isNull);

    final p = GpuPoint.of(5, [igpu, dgpu, silent])!;
    expect(p.percent, 80);
    expect(p.busiest!.name, 'dGPU');

    final idle = GpuPoint.of(5, [
      gpu('x', engines: {GpuEngineType.copy: 0}),
    ])!;
    expect(idle.percent, 0);
    expect(idle.busiest, isNull);
    expect(busiestEngine(gpu('x', engines: {GpuEngineType.copy: 0})), isNull);
    expect(GpuPoint.of(5, [silent]), isNull, reason: 'nothing reported');
  });

  test('drive point follows the busiest drive', () {
    final p = DrivePoint.of(5, [
      drive('sda', active: 12),
      drive('nvme0n1', active: 97),
    ]);
    expect(p.activePercent, 97);
    expect(p.busiest!.name, 'nvme0n1');

    final idle = DrivePoint.of(5, [drive('sda')]);
    expect(idle.activePercent, 0);
    expect(idle.busiest, isNull);
    expect(DrivePoint.of(5, const []).activePercent, 0);
  });

  test('nearest finds the closest point', () {
    final points = [0, 1000, 2000, 3000];
    int id(int t) => t;
    expect(nearest(points, 1400, id), 1000);
    expect(nearest(points, 1600, id), 2000);
    expect(nearest(points, -50, id), 0);
    expect(nearest(points, 9000, id), 3000);
    expect(nearest(<int>[], 10, id), isNull);
  });

  test('recognises Windows drive instances', () {
    expect(windowsDriveName('0 C: D:'), (0, 'C: D:'));
    expect(windowsDriveName('2'), (2, ''));
    expect(windowsDriveName('nvme0n1'), isNull);
  });

  group('one line per device', () {
    List<DeviceSeries> split(List<Map<String, double>> points) => splitByDevice(
      [for (final (i, p) in points.indexed) (i * 1000, p)],
      (p) => p.$1,
      (p) => [for (final e in p.$2.entries) (e.key, e.value)],
    );

    test('each device keeps its own values, in a stable order', () {
      final series = split([
        {'1 E:': 90, '0 C:': 5},
        {'0 C:': 7},
        {'0 C:': 9, '1 E:': 40},
      ]);
      expect(series.map((s) => s.key), ['0 C:', '1 E:']);
      expect(series[0].points.map((p) => p.value), [5, 7, 9]);
      // The stick was unplugged in between: no point, not a zero.
      expect(series[1].points.map((p) => p.timestampMs), [0, 2000]);
    });

    test('beyond four devices, the quietest share one line', () {
      final series = split([
        {'a': 1, 'b': 50, 'c': 2, 'd': 60, 'e': 70},
      ]);
      expect(series.map((s) => s.key), ['b', 'd', 'e', otherDevicesKey]);
      expect(series.last.points.single.value, 2, reason: 'their highest');
    });
  });

  test('adapter directions pair download and upload by adapter', () {
    final d = AdapterDirections.ofPoints([
      NetworkPoint.of(1, [
        adapter('wlan0', down: 50, up: 5),
        adapter('eth0', down: 100, up: 10),
      ]),
      NetworkPoint.of(2, [adapter('eth0', down: 200, up: 20)]),
    ]);
    expect([for (final s in d.received) s.key], ['eth0', 'wlan0']);
    expect([for (final s in d.sent) s.key], ['eth0', 'wlan0']);
    expect([for (final p in d.received[0].points) p.value], [100, 200]);
    expect([for (final p in d.sent[0].points) p.value], [10, 20]);
    expect(
      d.sent[1].points.single.value,
      5,
    ); // The sum of all adapters at each moment, in each direction.
    expect([for (final p in d.totalReceived) p.value], [150, 200]);
    expect([for (final p in d.totalSent) p.value], [15, 20]);
    expect(d.hasTotal, isTrue);
  });

  test('a virtual adapter is shown, but not counted twice', () {
    // A download by WSL: in through Ethernet, on to WSL through its adapter.
    final p = NetworkPoint.of(1, [
      adapter('Ethernet', down: 870, up: 6),
      adapter('vEthernet (WSL)', down: 5, up: 830, isVirtual: true),
    ]);
    expect((p.receivedBytesPerSec, p.sentBytesPerSec), (870, 6));
    // Then traffic between the computer and WSL only.
    final d = AdapterDirections.ofPoints([
      p,
      NetworkPoint.of(2, [
        adapter('Ethernet'),
        adapter('vEthernet (WSL)', up: 400, isVirtual: true),
      ]),
    ]);
    expect([for (final p in d.totalReceived) p.value], [870, 0]);
    expect([for (final p in d.totalSent) p.value], [6, 0]);
    expect([for (final p in d.sent[1].points) p.value], [830, 400]);
    expect(d.hasVirtual, isTrue);
  });

  test('adapter directions fold the quiet adapters alike on both sides', () {
    DeviceSeries s(String key, double v) =>
        DeviceSeries(key, [ChartPoint(1, v)]);
    // "e" is busy uploading only: it keeps its own line on both sides.
    final d = AdapterDirections.fold(
      [s('a', 9), s('b', 8), s('c', 1), s('d', 2), s('e', 0)],
      [s('a', 0), s('b', 0), s('c', 0), s('d', 0), s('e', 50)],
    );
    expect([for (final x in d.received) x.key], ['a', 'b', 'e', '']);
    expect([for (final x in d.sent) x.key], ['a', 'b', 'e', '']);
    expect(d.received.last.points.single.value, 2, reason: 'c and d');
    // The sum counts every adapter, not only those with a line of their own.
    expect(d.totalReceived.single.value, 20);
    expect(d.totalSent.single.value, 50);
    expect(AdapterDirections.fold(const [], const []).isEmpty, isTrue);
  });
}
