import 'package:a_better_taskmanager/src/model/time_window.dart';
import 'package:flutter_test/flutter_test.dart';

TimeWindow<int> _window(int ms) => TimeWindow<int>(
  window: Duration(milliseconds: ms),
  timestampMsOf: (v) => v,
);

void main() {
  test('keeps only values inside the window', () {
    final w = _window(1000);
    for (final t in [0, 400, 800, 1200, 1600]) {
      w.add(t);
    }
    expect(w.toList(), [800, 1200, 1600]);
    expect(w.latest, 1600);
  });

  test('covers the same span regardless of sampling rate', () {
    final fast = _window(1000);
    final slow = _window(1000);
    for (var t = 0; t <= 5000; t += 100) {
      fast.add(t);
    }
    for (var t = 0; t <= 5000; t += 500) {
      slow.add(t);
    }
    expect(fast.toList().first, 4000);
    expect(slow.toList().first, 4000);
    expect(fast.length, 11);
    expect(slow.length, 3);
  });

  test('ignores values older than the newest one', () {
    final w = _window(1000)
      ..add(500)
      ..add(100);
    expect(w.toList(), [500]);
  });

  test('is empty initially', () {
    final w = _window(1000);
    expect(w.isEmpty, isTrue);
    expect(w.latest, isNull);
  });
}
