import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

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

  testWidgets('hovering redraws only for a new moment, at most 30 a second', (
    tester,
  ) async {
    // Every redraw draws the whole window: at a mouse's rate, the app was a
    // GPU load of its own while the pointer moved over a chart.
    final moments = <int?>[];
    var builds = 0;
    await tester.pumpWidget(
      localizedApp(
        Center(
          child: SizedBox(
            width: 400,
            height: 200,
            child: LiveAreaChart(
              points: [
                for (var t = 0; t <= 10000; t += 1000) ChartPoint(t, 50),
              ],
              window: const Duration(seconds: 10),
              color: const Color(0xFFF2A600),
              tooltipBuilder: (p) {
                builds++;
                return '${p.timestampMs}';
              },
              onHoverMoment: moments.add,
            ),
          ),
        ),
      ),
    );
    final chart = tester.getRect(find.byType(LiveAreaChart));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(chart.center);
    await tester.pump();
    expect(moments, hasLength(1));
    expect(find.text('${moments.single}'), findsOneWidget);
    builds = 0;
    // Within the same moment: nothing to draw, even after the pause.
    for (var i = 0; i < 5; i++) {
      await mouse.moveBy(const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 7));
    }
    await tester.pump(chartHoverInterval);
    expect(builds, 0);
    expect(moments, hasLength(1));
    // Quickly across several moments: the first at once, the last after
    // the pause, the ones between skipped.
    for (var i = 0; i < 4; i++) {
      await mouse.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(moments, hasLength(2));
    await tester.pump(chartHoverInterval);
    expect(moments, hasLength(3));
    expect(find.text('${moments.last}'), findsOneWidget);
    // Leaving clears at once.
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(moments.last, isNull);
  });

  testWidgets('a mirrored chart keeps zero in the middle', (tester) async {
    final labels = <double>[];
    await tester.pumpWidget(
      localizedApp(
        Center(
          child: SizedBox(
            width: 400,
            height: 200,
            child: LiveAreaChart(
              points: const [ChartPoint(0, 3000), ChartPoint(1000, 3000)],
              lines: const [
                ChartLine(
                  [ChartPoint(0, 2000), ChartPoint(1000, 2000)],
                  Color(0xFFF2A600),
                  fill: true,
                ),
                ChartLine(
                  [ChartPoint(0, -1000), ChartPoint(1000, -1000)],
                  Color(0xFFF2A600),
                  fill: true,
                ),
              ],
              window: const Duration(seconds: 1),
              color: const Color(0xFFF2A600),
              autoScale: true,
              mirrored: true,
              ceiling: niceBytesCeiling,
              axisLabel: (v) {
                labels.add(v);
                return '$v';
              },
            ),
          ),
        ),
      ),
    );
    // As much room below zero as above: the axis runs from -max to max.
    expect(labels, containsAll([5120.0, 0.0, -5120.0]));
    expect(tester.takeException(), isNull);
  });
}
