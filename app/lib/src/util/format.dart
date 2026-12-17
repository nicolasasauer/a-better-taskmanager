import 'dart:math' as math;

import 'package:intl/intl.dart';

const _units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];

/// Formats a byte count with binary multiples (1 KB = 1024 B), using the
/// decimal separator of [locale] (e.g. `1.5 GB` in English, `1,5 GB` in German).
String formatBytes(int bytes, String locale, {int decimals = 1}) {
  if (bytes <= 0) return '0 B';
  var value = bytes.toDouble();
  var unit = 0;
  // Up while the value would show as 1024 or more after rounding (so
  // 1,048,575 B reads 1.0 MB, not 1,024.0 KB).
  final half = 0.5 / math.pow(10, decimals);
  while (value + half >= 1024 && unit < _units.length - 1) {
    value /= 1024;
    unit++;
  }
  if (unit == 0) return '$bytes B';
  final number = NumberFormat.decimalPatternDigits(
    locale: locale,
    decimalDigits: decimals,
  ).format(value);
  return '$number ${_units[unit]}';
}

/// The unit [formatBytes] picks for [bytes]: 0 for B, 1 for KB, 2 for MB
/// and so on.
int byteUnitOf(double bytes, {int decimals = 1}) {
  var value = bytes;
  var unit = 0;
  final half = 0.5 / math.pow(10, decimals);
  while (value + half >= 1024 && unit < _units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit;
}

/// Formats [bytes] in the given [unit] (see [byteUnitOf]), so the values of
/// one list share a unit and line up: `0.4 MB` beside `416.0 MB`.
String formatBytesIn(
  double bytes,
  int unit,
  String locale, {
  int decimals = 1,
}) {
  if (unit <= 0) return '${bytes.round()} B';
  final number = NumberFormat.decimalPatternDigits(
    locale: locale,
    decimalDigits: decimals,
  ).format(bytes / math.pow(1024, unit));
  return '$number ${_units[math.min(unit, _units.length - 1)]}';
}

/// A formatter for a list of byte [values] in one unit, that of the
/// largest: with two decimals where a value would otherwise show as zero
/// or lose its only digit, so small values keep a figure.
String Function(double) bytesFormatFor(Iterable<double> values, String locale) {
  final largest = values.fold(0.0, math.max);
  if (largest <= 0) return (v) => formatBytes(v.round(), locale);
  final unit = byteUnitOf(largest);
  final scale = math.pow(1024, unit);
  // Two decimals only where the largest is a small number in its unit
  // (`3.09 GB` above `0.30 GB`); beside `416.0 MB/s` a tenth is enough.
  final small =
      largest / scale < 10 && values.any((v) => v > 0 && v / scale < 0.95);
  final decimals = small ? 2 : 1;
  return (v) => v <= 0
      ? '0 ${_units[unit]}'
      : formatBytesIn(v, unit, locale, decimals: decimals);
}

/// Formats a percentage (0–100) without decimals following [locale]'s
/// conventions, e.g. `42%` in English and `42 %` in German.
String formatPercent(double percent, String locale) =>
    NumberFormat.percentPattern(locale).format(percent / 100);

/// Formats a percentage (0–100) with one decimal, for small per-process
/// values (e.g. `0.3%` / `0,3 %`).
String formatPercentPrecise(double percent, String locale) =>
    NumberFormat.decimalPercentPattern(
      locale: locale,
      decimalDigits: 1,
    ).format(percent / 100);

/// Formats an epoch timestamp as a local wall-clock time with seconds,
/// following [locale] (e.g. `2:32:05 PM` / `14:32:05`).
String formatClockTime(int timestampMs, String locale) =>
    DateFormat.Hms(locale)
        .format(DateTime.fromMillisecondsSinceEpoch(timestampMs));

/// Weekday and time without seconds, e.g. `Mon 14:03` (`Mo. 14:03` in
/// German), for moments that can lie days back.
String formatDayTime(int timestampMs, String locale) =>
    DateFormat.E(locale)
        .add_Hm()
        .format(DateTime.fromMillisecondsSinceEpoch(timestampMs));

/// Date and time without seconds, e.g. `Dec 1, 14:03` (`1. Dez., 14:03`),
/// for moments that can lie weeks back.
String formatDateTime(int timestampMs, String locale) =>
    DateFormat.MMMd(locale)
        .add_Hm()
        .format(DateTime.fromMillisecondsSinceEpoch(timestampMs));

/// A time of day without seconds, e.g. `14:03`.
String formatTimeOfDay(int timestampMs, String locale) =>
    DateFormat.Hm(locale)
        .format(DateTime.fromMillisecondsSinceEpoch(timestampMs));

/// Weekday and date, e.g. `Mon, Dec 7` (`Mo., 7. Dez.`), for a day.
String formatWeekdayDate(int timestampMs, String locale) =>
    DateFormat.MMMEd(locale)
        .format(DateTime.fromMillisecondsSinceEpoch(timestampMs));

/// Formats a temperature in degrees Celsius without decimals, e.g. `61 °C`
/// (with a narrow no-break space).
String formatCelsius(double celsius, String locale) =>
    '${NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 0).format(celsius)}\u202f°C';

/// Formats a clock speed: GHz with two decimals from 1 GHz, else MHz,
/// e.g. `3.20 GHz` / `3,20 GHz`, `800 MHz`.
String formatMhz(double mhz, String locale) => mhz >= 1000
    ? '${NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 2).format(mhz / 1000)}\u00a0GHz'
    : '${NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 0).format(mhz)}\u00a0MHz';

/// Formats a power in watts with one decimal, e.g. `7.3 W` / `7,3 W`.
String formatWatts(double watts, String locale) =>
    '${NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 1).format(watts)}\u00a0W';

/// Formats a whole number with [locale]'s grouping, e.g. `1,250` / `1.250`.
String formatCount(num value, String locale) =>
    NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: 0,
    ).format(value);

/// A short date, e.g. `Dec 7` (`7. Dez.`).
String formatShortDate(int timestampMs, String locale) =>
    DateFormat.MMMd(locale)
        .format(DateTime.fromMillisecondsSinceEpoch(timestampMs));

/// Local midnight of the day before [midnight] (itself a local midnight).
/// Not 24 hours earlier: across a daylight-saving change that is 23:00 or
/// 01:00, and "yesterday" would never match.
DateTime previousDay(DateTime midnight) =>
    DateTime(midnight.year, midnight.month, midnight.day - 1);
