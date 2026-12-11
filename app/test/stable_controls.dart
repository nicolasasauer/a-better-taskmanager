// Checks for rule L1/L2 of docs/ui-quality-checklist.md: a control never
// moves or changes size when it is clicked or when its state or label
// changes, and neither do its neighbours.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The rects of [toggle], each of its segments and [neighbours], by name.
Map<String, Rect> _rects(
  WidgetTester tester,
  Finder toggle,
  Finder segments,
  List<Finder> neighbours,
) => {
  'the control': tester.getRect(toggle),
  for (var i = 0; i < segments.evaluate().length; i++)
    'segment $i': tester.getRect(segments.at(i)),
  for (final (i, n) in neighbours.indexed)
    'neighbour $i ($n)': tester.getRect(n),
};

/// Taps each segment of the segmented button [toggle] in turn and then the
/// first one again, and expects the button, every segment and every one of
/// [neighbours] to keep its place and size after each tap.
Future<void> expectStableSegments(
  WidgetTester tester,
  Finder toggle, {
  List<Finder> neighbours = const [],
}) async {
  expect(toggle, findsOneWidget);
  final segments = find.descendant(
    of: toggle,
    matching: find.byType(TextButton),
  );
  final count = segments.evaluate().length;
  expect(count, greaterThan(1), reason: 'a toggle has several segments');
  final before = _rects(tester, toggle, segments, neighbours);
  for (final i in [for (var i = 1; i < count; i++) i, 0]) {
    await tester.tap(segments.at(i), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(
      _rects(tester, toggle, segments, neighbours),
      before,
      reason: 'after choosing segment $i of $toggle',
    );
  }
}

/// Taps the button [button] (e.g. "Pause" ↔ "Back to live") [times] times
/// and expects it and [neighbours] to keep their place and size, whatever
/// its label says.
Future<void> expectStableButton(
  WidgetTester tester,
  Finder button, {
  List<Finder> neighbours = const [],
  int times = 2,
}) async {
  expect(button, findsOneWidget);
  final before = _rects(tester, button, find.byKey(const Key('none')), [
    ...neighbours,
  ]);
  for (var i = 1; i <= times; i++) {
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      _rects(tester, button, find.byKey(const Key('none')), neighbours),
      before,
      reason: 'after tap $i on $button',
    );
  }
}
