import 'package:a_better_taskmanager/src/ui/update_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('passes on at most one notification per interval of data time', () {
    final source = ChangeNotifier();
    var now = 0;
    final gate = UpdateGate(source, clockMs: () => now)
      ..minInterval = const Duration(seconds: 1);
    var count = 0;
    gate.addListener(() => count++);

    for (; now < 3000; now += 100) {
      source.notifyListeners();
    }
    expect(count, 3, reason: 'at 0, 1000 and 2000 ms');
    now = 500; // the clock went back (e.g. a new history): pass on
    source.notifyListeners();
    expect(count, 4);
    gate.dispose();
  });

  test('passes everything on without an interval, nothing while hidden', () {
    final source = ChangeNotifier();
    final gate = UpdateGate(source, clockMs: () => 0);
    var count = 0;
    gate.addListener(() => count++);
    source.notifyListeners();
    source.notifyListeners();
    expect(count, 2);

    gate.visible = false;
    source.notifyListeners();
    expect(count, 2);
    gate.visible = true;
    source.notifyListeners();
    expect(count, 3);
    gate.dispose();
  });

  test('a chart redraws about when it moves by a pixel', () {
    expect(redrawInterval(const Duration(minutes: 1)), Duration.zero);
    expect(
      redrawInterval(const Duration(minutes: 5)),
      const Duration(milliseconds: 500),
    );
    expect(
      redrawInterval(const Duration(minutes: 15)),
      const Duration(seconds: 1),
    );
    expect(redrawInterval(const Duration(days: 7)), const Duration(seconds: 1));
  });
}
