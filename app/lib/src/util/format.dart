const _units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];

/// Formats a byte count with binary multiples (1 KB = 1024 B).
String formatBytes(int bytes, {int decimals = 1}) {
  if (bytes <= 0) return '0 B';
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < _units.length - 1) {
    value /= 1024;
    unit++;
  }
  return unit == 0
      ? '$bytes B'
      : '${value.toStringAsFixed(decimals)} ${_units[unit]}';
}

/// Formats a percentage (0–100) without decimals, e.g. `42 %`.
String formatPercent(double percent) => '${percent.round()} %';
