import 'package:a_better_taskmanager/src/model/devices.dart';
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
}
