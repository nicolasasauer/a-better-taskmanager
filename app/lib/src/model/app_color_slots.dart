import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// A colour taken from an app's icon: the icon's own colour [argb], and
/// which [variant] of it (0: as it is), so that it stands apart from the
/// colours of other apps on screen. How it is drawn is up to the UI.
@immutable
class IconColor {
  const IconColor(this.argb, [this.variant = 0]);

  final int argb;
  final int variant;

  Map<String, Object> toJson() => {
    'rgb': '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
    'v': variant,
  };

  static IconColor? fromJson(Object? json) {
    if (json is! Map) return null;
    final (rgb, v) = (json['rgb'], json['v']);
    if (rgb is! String || v is! int || v < 0) return null;
    final value = rgb.length == 7 && rgb.startsWith('#')
        ? int.tryParse(rgb.substring(1), radix: 16)
        : null;
    return value == null ? null : IconColor(0xFF000000 | value, v);
  }

  @override
  bool operator ==(Object other) =>
      other is IconColor && other.argb == argb && other.variant == variant;

  @override
  int get hashCode => Object.hash(argb, variant);

  @override
  String toString() =>
      'IconColor(#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}, '
      '$variant)';
}

/// Which colour each app (by program name, case-insensitive) has: one taken
/// from its icon (see [setIconColor]), or until then and for apps without a
/// colourful icon a palette slot.
///
/// A new app gets its preferred slot (a fixed hash of its name) if no
/// other app uses it, otherwise the least used slot after it, so the apps
/// on screen at the same time rarely share a colour. Once given, a colour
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
  final LinkedHashMap<String, IconColor> _icons = LinkedHashMap();

  /// Takes the palette slot from the app [name]: it gets one afresh when
  /// next asked.
  void forgetSlot(String name) {
    if (_slots.remove(name.toLowerCase()) != null) onChanged?.call(encode());
  }

  /// Whether the app [name] has a palette slot already.
  bool hasSlot(String name) => _slots.containsKey(name.toLowerCase());

  /// The colour taken from the icon of the app [name], if it has one.
  IconColor? iconColorOf(String name) => _icons[name.toLowerCase()];

  /// Gives the app [name] the colour [color] from its icon, in place of its
  /// palette slot.
  void setIconColor(String name, IconColor color) {
    final key = name.toLowerCase();
    if (_icons[key] == color) return;
    _slots.remove(key);
    _icons.remove(key);
    _icons[key] = color;
    if (_icons.length > capacity) _icons.remove(_icons.keys.first);
    onChanged?.call(encode());
  }

  /// The slot of the app [name], giving it one if it has none yet: of the
  /// least used slots, the first from its preferred one that [fits] (the
  /// UI passes whether the slot's colour stands apart from the apps on
  /// screen), else the first. Apps with a colour from their icon still have
  /// a slot: their palette colour where only the palette will do.
  int slotOf(String name, {bool Function(int slot)? fits}) {
    final key = name.toLowerCase();
    final known = _slots[key];
    if (known != null) return known;
    if (_icons.containsKey(key)) return preferredSlot(key, slotCount);
    final used = List.filled(slotCount, 0);
    for (final s in _slots.values) {
      used[s]++;
    }
    final fewest = used.reduce((a, b) => a < b ? a : b);
    final preferred = preferredSlot(key, slotCount);
    int? slot;
    int? firstFewest;
    for (var i = 0; i < slotCount; i++) {
      final candidate = (preferred + i) % slotCount;
      if (used[candidate] != fewest) continue;
      firstFewest ??= candidate;
      if (fits == null || fits(candidate)) {
        slot = candidate;
        break;
      }
    }
    slot ??= firstFewest ?? preferred;
    _slots[key] = slot;
    if (_slots.length > capacity) _slots.remove(_slots.keys.first);
    onChanged?.call(encode());
    return slot;
  }

  /// Marks stored colours as chosen apart from the colours on screen.
  static const _formatKey = '_format';
  static const _format = 6;

  /// The colours as text to store: a slot number, or the icon colour.
  String encode() => jsonEncode({
    _formatKey: _format,
    ..._slots,
    for (final MapEntry(:key, :value) in _icons.entries) key: value.toJson(),
  });

  void _restore(String? stored) {
    if (stored == null) return;
    try {
      final map = jsonDecode(stored);
      if (map is! Map) return;
      // Colours stored in an older format are chosen afresh, once: slots
      // from before colours came from icons were given without looking at
      // the colours on screen, and many apps shared one.
      final current = map[_formatKey] == _format;
      for (final MapEntry(:key, :value) in map.entries) {
        if (key is! String || key == _formatKey) continue;
        if (current && value is int && value >= 0 && value < slotCount) {
          _slots[key] = value;
        } else if (current) {
          if (IconColor.fromJson(value) case final icon?) _icons[key] = icon;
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
