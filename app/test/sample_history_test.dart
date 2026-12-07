import 'package:a_better_taskmanager/src/model/sample_history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('drops the oldest value when full', () {
    final h = SampleHistory<int>(3);
    for (var i = 0; i < 5; i++) {
      h.add(i);
    }
    expect(h.toList(), [2, 3, 4]);
    expect(h.latest, 4);
  });

  test('clamps capacity to at least one', () {
    final h = SampleHistory<int>(0)
      ..add(1)
      ..add(2);
    expect(h.length, 1);
    expect(h.latest, 2);
  });

  test('is empty initially', () {
    final h = SampleHistory<int>(2);
    expect(h.isEmpty, isTrue);
    expect(h.latest, isNull);
  });
}
