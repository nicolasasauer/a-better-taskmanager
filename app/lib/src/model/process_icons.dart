import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../rust/api/icons.dart' as rust;

/// Where program icons come from.
abstract class ProcessIconSource {
  /// PNG bytes of the icon of process [name] running [exePath], or `null`.
  Future<Uint8List?> icon(String name, String? exePath);
}

class RustProcessIconSource implements ProcessIconSource {
  const RustProcessIconSource();

  @override
  Future<Uint8List?> icon(String name, String? exePath) async {
    try {
      return await rust.processIcon(name: name, exePath: exePath);
    } catch (_) {
      // No icon is no reason to fail: the row shows a placeholder.
      return null;
    }
  }
}

/// Program icons, loaded once per program and kept as decoded-once images.
class ProcessIconCache extends ChangeNotifier {
  ProcessIconCache(this.source, {this.onIcon});

  final ProcessIconSource source;

  /// Called with each icon found, by the process name it was asked for.
  final void Function(String name, Uint8List png)? onIcon;
  final _images = <String, ImageProvider?>{};
  final _loading = <String>{};
  bool _disposed = false;

  static String keyOf(String name, String? exePath) =>
      (exePath ?? name).toLowerCase();

  /// Whether the icon of this program has been looked up.
  bool isKnown(String name, String? exePath) =>
      _images.containsKey(keyOf(name, exePath));

  /// The icon, or `null` while loading or when there is none.
  ImageProvider? imageFor(String name, String? exePath) =>
      _images[keyOf(name, exePath)];

  /// Looks the icon up (once); listeners hear when it's there.
  void load(String name, String? exePath) {
    final key = keyOf(name, exePath);
    if (_images.containsKey(key) || !_loading.add(key)) return;
    source.icon(name, exePath).then((bytes) {
      // The shell asks for icons of running apps on its own, so a lookup
      // can end after the window (and this cache) is gone.
      if (_disposed) return;
      _loading.remove(key);
      final found = bytes != null && bytes.isNotEmpty;
      _images[key] = found ? MemoryImage(bytes) : null;
      if (found) onIcon?.call(name, bytes);
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Makes a [ProcessIconCache] available to [ProcessIcon]s below.
class ProcessIconScope extends InheritedWidget {
  const ProcessIconScope({
    super.key,
    required this.cache,
    required super.child,
  });

  final ProcessIconCache cache;

  static ProcessIconCache? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProcessIconScope>()?.cache;

  @override
  bool updateShouldNotify(ProcessIconScope old) => old.cache != cache;
}
