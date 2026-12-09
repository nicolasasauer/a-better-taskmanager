import 'dart:collection';
import 'dart:convert';

/// Which palette slot each app (by program name, case-insensitive) has.
///
/// A new app gets its preferred slot (a fixed hash of its name) if no
/// other app uses it, otherwise the least used slot after it, so the apps
/// on screen at the same time rarely share a colour. Once given, a slot
/// stays: it is stored (see [encode]) and comes back on the next start.
class AppColorSlots {
  AppColorSlots({
    required this.slotCount,
    String? stored,
    this.onChanged,
    this.capacity = 512,
  }) {
    _restore(stored);
  }

  /// How many colours there are.
  final int slotCount;

  /// The most apps remembered; the ones given a slot longest ago are
  /// forgotten first.
  final int capacity;

  /// Called with [encode] after a new app got its slot.
  final void Function(String encoded)? onChanged;

  final LinkedHashMap<String, int> _slots = LinkedHashMap();

  /// The slot of the app [name], giving it one if it has none yet.
  int slotOf(String name) {
    final key = name.toLowerCase();
    final known = _slots[key];
    if (known != null) return known;
    final used = List.filled(slotCount, 0);
    for (final s in _slots.values) {
      used[s]++;
    }
    final fewest = used.reduce((a, b) => a < b ? a : b);
    final preferred = preferredSlot(key, slotCount);
    var slot = preferred;
    for (var i = 0; i < slotCount; i++) {
      final candidate = (preferred + i) % slotCount;
      if (used[candidate] == fewest) {
        slot = candidate;
        break;
      }
    }
    _slots[key] = slot;
    if (_slots.length > capacity) _slots.remove(_slots.keys.first);
    onChanged?.call(encode());
    return slot;
  }

  /// The slots as text to store.
  String encode() => jsonEncode(_slots);

  void _restore(String? stored) {
    if (stored == null) return;
    try {
      final map = jsonDecode(stored);
      if (map is! Map) return;
      for (final MapEntry(:key, :value) in map.entries) {
        if (key is String && value is int && value >= 0 && value < slotCount) {
          _slots[key] = value;
        }
      }
    } on FormatException {
      // Stored by another version or damaged: start afresh.
    }
  }

  /// A fixed hash of [name] (FNV-1a over its lower-case code units) onto
  /// [slotCount] slots: the same on every run and platform.
  static int preferredSlot(String name, int slotCount) {
    var hash = 0x811c9dc5;
    for (final unit in name.toLowerCase().codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash % slotCount;
  }
}
