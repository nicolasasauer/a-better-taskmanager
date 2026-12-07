import 'package:a_better_taskmanager/src/model/memory_pressure.dart';
import 'package:flutter_test/flutter_test.dart';

const gb = 1 << 30;
const mb = 1 << 20;

void main() {
  MemoryPressure classify({
    required int used,
    int total = 16 * gb,
    int? commitUsed,
    int? commitLimit,
    double pageOut = 0,
  }) => classifyMemoryPressure(
    usedBytes: used,
    totalBytes: total,
    commitUsedBytes: commitUsed,
    commitLimitBytes: commitLimit,
    recentPageOutBytesPerSec: pageOut,
  );

  test('plenty of available memory is relaxed', () {
    expect(classify(used: 8 * gb), MemoryPressure.relaxed);
    expect(classify(used: 0, total: 0), MemoryPressure.relaxed);
  });

  test('little available memory or a high commit charge is tight', () {
    expect(classify(used: 15 * gb), MemoryPressure.tight);
    expect(
      classify(used: 8 * gb, commitUsed: 31 * gb, commitLimit: 32 * gb),
      MemoryPressure.tight,
    );
  });

  test('paging out under low memory is swapping', () {
    expect(classify(used: 13 * gb, pageOut: 4.0 * mb), MemoryPressure.swapping);
    expect(
      classify(used: 15 * gb, pageOut: 0.5 * mb),
      MemoryPressure.tight,
      reason: 'a trickle of paging is not swapping yet',
    );
  });

  test('paging out with plenty of free memory is harmless', () {
    // e.g. Windows writing memory-mapped files, or Linux swapping idle pages.
    expect(classify(used: 4 * gb, pageOut: 50.0 * mb), MemoryPressure.relaxed);
  });
}
