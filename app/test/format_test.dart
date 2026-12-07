import 'package:a_better_taskmanager/src/util/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatBytes uses binary units', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(512), '512 B');
    expect(formatBytes(1536), '1.5 KB');
    expect(formatBytes(16 * 1024 * 1024 * 1024), '16.0 GB');
  });

  test('formatPercent rounds', () {
    expect(formatPercent(42.4), '42 %');
    expect(formatPercent(99.6), '100 %');
  });
}
