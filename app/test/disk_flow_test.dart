import 'package:a_better_taskmanager/src/model/devices.dart';
import 'package:a_better_taskmanager/src/model/disk_flow.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/disk_flow_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const mb = 1 << 20;

DriveSample drive(String name, {int read = 0, int write = 0}) => DriveSample(
  name: name,
  activePercent: 50,
  readBytesPerSec: read,
  writeBytesPerSec: write,
);

void main() {
  test("a program's processes are one node, with the busiest one's ID", () {
    final flow = diskFlow(
      drives: [drive('C:', read: 10 * mb, write: 4 * mb)],
      processes: [
        process(1, 'claude.exe', read: 1 * mb),
        process(2, 'claude.exe', read: 5 * mb, write: 1 * mb),
        process(3, 'claude.exe', write: 1 * mb),
        process(4, 'backup', read: 2 * mb, write: 2 * mb),
      ],
    );
    final claude = flow.processes.first;
    expect(claude.label, 'claude.exe');
    expect(claude.count, 3);
    expect(claude.pid, 2);
    expect(claude.readBytesPerSec, 6 * mb);
    expect(claude.writeBytesPerSec, 2 * mb);
    expect(flow.processes.where((p) => p.label == 'claude.exe'), hasLength(1));
    expect(flow.processes[1].label, 'backup');
    expect(flow.processes[1].count, 1);
  });

  test('one drive: every band is exact; the rest is unattributed', () {
    final flow = diskFlow(
      drives: [drive('C:', read: 100 * mb, write: 10 * mb)],
      processes: [
        process(1, 'copy', read: 60 * mb, write: 8 * mb),
        process(2, 'idle'),
      ],
    );
    expect(flow.estimated, isFalse);
    expect(
      [for (final p in flow.processes) p.kind],
      [FlowNodeKind.process, FlowNodeKind.unattributed],
    );
    expect(flow.processes[0].readBytesPerSec, 60 * mb);
    expect(flow.processes[1].readBytesPerSec, 40 * mb);
    expect(flow.processes[1].writeBytesPerSec, 2 * mb);
    expect(
      flow.reads.map((l) => l.bytesPerSec).reduce((a, b) => a + b),
      100 * mb,
    );
    expect(
      flow.writes.map((l) => l.bytesPerSec).reduce((a, b) => a + b),
      10 * mb,
    );
  });

  test(
    'programs reading from the cache are scaled to what the drives moved',
    () {
      final flow = diskFlow(
        drives: [drive('C:', read: 10 * mb)],
        processes: [
          process(1, 'a', read: 30 * mb),
          process(2, 'b', read: 10 * mb),
        ],
      );
      expect(flow.processes.map((p) => p.readBytesPerSec), [
        7.5 * mb,
        2.5 * mb,
      ]);
      expect(
        flow.processes.where((p) => p.kind == FlowNodeKind.unattributed),
        isEmpty,
      );
    },
  );

  test('several drives split a program in proportion, marked estimated', () {
    final flow = diskFlow(
      drives: [
        drive('C:', write: 30 * mb),
        drive('D:', write: 10 * mb),
      ],
      processes: [process(1, 'backup', write: 40 * mb)],
    );
    expect(flow.estimated, isTrue);
    expect(flow.writeDrives.map((d) => d.label), ['C:', 'D:']);
    expect(flow.writes.map((l) => (l.to, l.bytesPerSec)), [
      (0, 30.0 * mb),
      (1, 10.0 * mb),
    ]);
  });

  test('the busiest programs get a node each, the rest share one', () {
    final flow = diskFlow(
      drives: [drive('C:', read: 45 * mb)],
      processes: [for (var i = 1; i <= 9; i++) process(i, 'p$i', read: i * mb)],
      top: 3,
    );
    expect(flow.processes.map((p) => p.label).take(3), ['p9', 'p8', 'p7']);
    expect(flow.processes[3].kind, FlowNodeKind.others);
    expect(flow.processes[3].readBytesPerSec, 21 * mb); // 1 + … + 6
  });

  test('idle drives give an empty flow', () {
    final flow = diskFlow(drives: [drive('C:')], processes: [process(1, 'a')]);
    expect(flow.isEmpty, isTrue);
  });

  testWidgets('the card names the programs and opens one on a click', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <int>[];
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: DiskFlowCard(
            flow: diskFlow(
              drives: [drive('C:', read: 100 * mb, write: 10 * mb)],
              processes: [process(7, 'llama-server', read: 20 * mb)],
            ),
            onOpenProcess: opened.add,
          ),
        ),
      ),
    );
    final semantics = tester.getSemantics(find.byType(CustomPaint).last);
    expect(semantics.value, contains('llama-server: reads 20.0 MB/s'));
    expect(semantics.value, contains('Not attributed to a process'));
    expect(find.text('Disk flow now'), findsOne);

    // The first program's box sits at the top of the middle column.
    final paint = tester.getRect(find.byType(CustomPaint).last);
    await tester.tapAt(Offset(paint.center.dx, paint.top + 36));
    expect(opened, [7]);
  });

  test('drives over a span are averaged, so they match the programs', () {
    final points = [
      DrivePoint.of(900, [drive('C:', read: 100 * mb)]),
      DrivePoint.of(1100, [drive('C:', read: 2 * mb, write: 4 * mb)]),
      DrivePoint.of(1200, [drive('C:', read: 4 * mb)]),
      DrivePoint.of(2500, [drive('C:', read: 9 * mb)]),
    ];
    final over = drivesOver(points, 1000, 2000)!;
    expect(over.single.readBytesPerSec, 3 * mb);
    expect(over.single.writeBytesPerSec, 2 * mb);
    // No reading in the span: the nearest one.
    expect(drivesOver(points, 2000, 2400)!.single.readBytesPerSec, 9 * mb);
    expect(drivesOver(const [], 0, 1), isNull);
  });

  test('a past moment is drawn from what each process read and wrote', () {
    final flow = diskFlowOf(
      drives: [drive('C:', read: 10 * mb, write: 4 * mb)],
      processes: [(pid: 4, name: 'backup', read: 6 * mb, write: 4 * mb)],
    );
    expect(flow.processes.first.label, 'backup');
    expect(flow.processes.first.readBytesPerSec, 6 * mb);
    expect(flow.writes.single.bytesPerSec, 4 * mb);
  });

  testWidgets('a new flow glides in; the same one again changes nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget card(DiskFlow flow, {String? time}) => localizedApp(
      Scaffold(
        body: DiskFlowCard(flow: flow, time: time),
      ),
    );
    DiskFlow flow(int read) => diskFlow(
      drives: [drive('C:', read: 100 * mb)],
      processes: [process(7, 'llama-server', read: read * mb)],
    );
    await tester.pumpWidget(card(flow(20)));
    expect(tester.hasRunningAnimations, isFalse);

    // Built again from the same readings, as on every redraw: still.
    await tester.pumpWidget(card(flow(20)));
    expect(tester.hasRunningAnimations, isFalse);

    // New readings: the bands move over, in a fraction of a second.
    await tester.pumpWidget(card(flow(60), time: '12:00:01'));
    expect(find.text('Disk flow at 12:00:01'), findsOne);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(DiskFlowCard.transition ~/ 2);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(DiskFlowCard.transition);
    expect(tester.hasRunningAnimations, isFalse);

    // Idle: the bands fade out, then the card says so.
    await tester.pumpWidget(
      card(diskFlow(drives: [drive('C:')], processes: const [])),
    );
    expect(find.text('The drives are idle.'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('The drives are idle.'), findsOne);
  });
}
