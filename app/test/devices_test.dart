import 'package:a_better_taskmanager/src/model/devices.dart';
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
}
