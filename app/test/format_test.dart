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
}
