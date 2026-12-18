import 'package:flutter/services.dart';

/// Size of the mini view's window, in logical pixels.
const miniWindowSize = Size(244, 134);

/// Switches the app's own window between the full view and the mini view:
/// a small window without a frame that stays above other windows and can be
/// dragged anywhere.
abstract interface class WindowMode {
  /// Makes the window [size] large, frameless and always on top, at
  /// [position] (screen pixels, as [exitMini] returned it) or, without one,
  /// in the top right corner of the screen it is on. Remembers where the
  /// full window was. Returns whether the window changed.
  Future<bool> enterMini(Size size, {Offset? position});

  /// Puts the window back where and as it was before [enterMini]. Returns
  /// where the mini window was (screen pixels), to open it there next time,
  /// or `null` where the platform doesn't say.
  Future<Offset?> exitMini();

  /// Moves the window with the pointer, while its button stays pressed.
  Future<void> startDrag();
}

/// The runner's own window code (windows/runner/window_mode.cpp,
/// linux/runner/window_mode.cc), over a method channel.
class NativeWindowMode implements WindowMode {
  const NativeWindowMode();

  static const _channel = MethodChannel('glasstask/window');

  @override
  Future<bool> enterMini(Size size, {Offset? position}) async =>
      await _channel.invokeMethod<bool>('enterMini', {
        'width': size.width,
        'height': size.height,
        if (position != null) 'x': position.dx,
        if (position != null) 'y': position.dy,
      }) ??
      false;

  @override
  Future<Offset?> exitMini() async {
    final at = await _channel.invokeMapMethod<String, Object?>('exitMini');
    final x = at?['x'], y = at?['y'];
    return x is num && y is num ? Offset(x.toDouble(), y.toDouble()) : null;
  }

  @override
  Future<void> startDrag() => _channel.invokeMethod<void>('startDrag');
}
