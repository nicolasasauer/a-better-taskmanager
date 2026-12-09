import 'package:a_better_taskmanager/src/ui/folder_treemap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('areas follow the values, inside the bounds, without overlap', () {
    const bounds = Rect.fromLTWH(0, 0, 600, 400);
    final values = <double>[500, 300, 120, 50, 20, 10];
    final rects = squarify(values, bounds);
    final total = values.reduce((a, b) => a + b);
    for (final (i, r) in rects.indexed) {
      expect(r.width * r.height, closeTo(values[i] / total * 240000, 1));
      expect(bounds.inflate(0.01).contains(r.topLeft), isTrue);
      expect(bounds.inflate(0.01).contains(r.bottomRight), isTrue);
      for (final o in rects.skip(i + 1)) {
        final overlap = r.intersect(o);
        expect(overlap.width <= 0.01 || overlap.height <= 0.01, isTrue);
      }
    }
    // Squarified: no sliver thinner than a fifth of its length here.
    for (final r in rects.take(4)) {
      final ratio = r.longestSide / r.shortestSide;
      expect(ratio, lessThan(5));
    }
  });

  test('nothing to lay out gives empty rectangles', () {
    expect(squarify([], const Rect.fromLTWH(0, 0, 10, 10)), isEmpty);
    expect(squarify([0, 0], const Rect.fromLTWH(0, 0, 10, 10)), [
      Rect.zero,
      Rect.zero,
    ]);
  });
}
