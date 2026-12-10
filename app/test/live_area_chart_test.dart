import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ceilings cope with values that are not numbers', () {
    expect(niceCeiling(double.nan), 1);
    expect(niceCeiling(double.infinity), 1);
    expect(niceBytesCeiling(double.nan), 1024);
    expect(niceBytesCeiling(double.infinity), 1024);
  });

  test('niceCeiling rounds up to 1, 2 or 5 times a power of ten', () {
    expect(niceCeiling(0), 1);
    expect(niceCeiling(3), 5);
    expect(niceCeiling(7), 10);
    expect(niceCeiling(10), 10);
    expect(niceCeiling(1234), 2000);
    expect(niceCeiling(52e6), 1e8);
  });

  test('niceBytesCeiling rounds within binary units', () {
    expect(niceBytesCeiling(0), 1024, reason: 'idle charts get a 1 KiB axis');
    expect(niceBytesCeiling(700), 1024);
    expect(niceBytesCeiling(5000), 5 * 1024);
    expect(niceBytesCeiling(52 * 1048576), 100 * 1048576);
    expect(niceBytesCeiling(476.8 * 1048576), 500 * 1048576);
    expect(niceBytesCeiling(900 * 1048576), 1000 * 1048576);
  });

  test('visibleRange keeps one point beyond each edge', () {
    final points = [for (var t = 0; t <= 1000; t += 100) ChartPoint(t, 1)];
    final visible = visibleRange(points, 300, 600);
    expect(
      [for (final p in visible) p.timestampMs],
      [200, 300, 400, 500, 600, 700],
    );
    expect(visibleRange(points, -100, 2000), same(points));
    expect(visibleRange(const [], 0, 100), isEmpty);
  });
}
