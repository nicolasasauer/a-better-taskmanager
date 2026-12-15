import 'package:a_better_taskmanager/src/util/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  group('formatBytes', () {
    test('uses binary units', () {
      expect(formatBytes(0, 'en'), '0 B');
      expect(formatBytes(512, 'en'), '512 B');
      expect(formatBytes(1536, 'en'), '1.5 KB');
      expect(formatBytes(16 * 1024 * 1024 * 1024, 'en'), '16.0 GB');
    });

    test('uses the locale decimal separator', () {
      expect(formatBytes(1536, 'de'), '1,5 KB');
    });
  });

  group('formatPercent', () {
    test('rounds to whole percent', () {
      expect(formatPercent(42.4, 'en'), '42%');
      expect(formatPercent(99.6, 'en'), '100%');
    });

    test('follows German spacing', () {
      // German puts a (non-breaking) space before the percent sign.
      expect(formatPercent(42, 'de'), '42 %');
    });
  });

  test('formatBytes moves up a unit when rounding reaches 1024', () {
    expect(formatBytes(1048575, 'en'), '1.0 MB');
    expect(formatBytes(1048524, 'en'), '1,023.9 KB');
    expect(formatBytes((1 << 30) - 1, 'en'), '1.0 GB');
    expect(formatBytes(1023, 'en'), '1023 B');
    // The largest int: petabytes, no overflow.
    expect(formatBytes(9223372036854775807, 'en'), '8,192.0 PB');
  });

  // Meaningful where the local time zone has daylight saving time, e.g.
  // TZ=Europe/Berlin flutter test test/format_test.dart
  test('the day before a daylight-saving change is still the day before', () {
    for (final today in [DateTime(2026, 3, 30), DateTime(2026, 10, 26)]) {
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      expect(previousDay(today), yesterday);
    }
    expect(previousDay(DateTime(2026, 1, 1)), DateTime(2025, 12, 31));
  });

  test('a list of byte values shares the unit of the largest', () {
    const kb = 1024.0, mb = kb * 1024, gb = mb * 1024;
    // Beside hundreds of MB/s, a tenth is enough.
    final disk = bytesFormatFor([416 * mb, 6 * mb, 300 * kb, 68 * kb], 'de');
    expect(disk(416 * mb), '416,0 MB');
    expect(disk(300 * kb), '0,3 MB');
    expect(disk(68 * kb), '0,1 MB');
    // A few GB: two decimals keep the small ones readable.
    final memory = bytesFormatFor([3.09 * gb, 0.3 * gb], 'en');
    expect(memory(3.09 * gb), '3.09 GB');
    expect(memory(0.3 * gb), '0.30 GB');
    // All in the same unit, as before.
    final swap = bytesFormatFor([240 * mb, 2 * mb], 'en');
    expect(swap(2 * mb), '2.0 MB');
    expect(swap(0), '0 MB');
  });
}
