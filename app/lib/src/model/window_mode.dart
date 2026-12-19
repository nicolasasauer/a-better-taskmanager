import 'package:flutter/services.dart';

/// Size of the mini view's window, in logical pixels.
const miniWindowSize = Size(244, 134);

/// What switching the window between the full and the mini view does.
class WindowChange {
  const WindowChange({this.from, this.to, this.miniPosition});

  /// Where the window's content area is and where [WindowMode.animate]
  /// takes it, in screen pixels; `null` where the window changes at once.
  final Rect? from;
  final Rect? to;

  /// Where the mini window was (screen pixels), when leaving it.
  final Offset? miniPosition;

  /// Whether the window moves in steps, by [WindowMode.animate].
  bool get animated => from != null && to != null;
}

/// Switches the app's own window between the full view and the mini view:
/// a small window without a frame that stays above other windows and can be
/// dragged anywhere.
///
/// A switch has two steps where the platform animates it: [enterMini] or
/// [exitMini] prepare it and say where the window goes, so that the view
/// can keep its content still on the screen while the window grows or
/// shrinks around it; [animate] then moves the window.
abstract interface class WindowMode {
  /// Makes the window [size] large, frameless and always on top, at
  /// [position] (screen pixels, as [exitMini] said) or, without one, in the
  /// top right corner of the screen it is on. Remembers where the full
  /// window was. `null` if the window can't change.
  Future<WindowChange?> enterMini(Size size, {Offset? position});

  /// Puts the window back where and as it was before [enterMini].
  Future<WindowChange> exitMini();

  /// Moves the window as the last [enterMini] or [exitMini] prepared it;
  /// done once it has arrived.
  Future<void> animate();

  /// Moves the window with the pointer, while its button stays pressed.
  Future<void> startDrag();
}

/// The runner's own window code (windows/runner/window_mode.cpp,
/// linux/runner/window_mode.cc), over a method channel.
class NativeWindowMode implements WindowMode {
  const NativeWindowMode();

  static const _channel = MethodChannel('glasstask/window');

  static Rect? _rect(Object? value) {
    if (value is! List || value.length != 4) return null;
    final [l, t, r, b] = [for (final v in value) (v as num).toDouble()];
    return Rect.fromLTRB(l, t, r, b);
  }

  @override
  Future<WindowChange?> enterMini(Size size, {Offset? position}) async {
    final answer = await _channel.invokeMethod<Object?>('enterMini', {
      'width': size.width,
      'height': size.height,
      if (position != null) 'x': position.dx,
      if (position != null) 'y': position.dy,
    });
    return switch (answer) {
      true => const WindowChange(),
      final Map<Object?, Object?> m => WindowChange(
        from: _rect(m['from']),
        to: _rect(m['to']),
      ),
      _ => null,
    };
  }

  @override
  Future<WindowChange> exitMini() async {
    final m = await _channel.invokeMapMethod<String, Object?>('exitMini');
    final x = m?['x'], y = m?['y'];
    return WindowChange(
      from: _rect(m?['from']),
      to: _rect(m?['to']),
      miniPosition: x is num && y is num
          ? Offset(x.toDouble(), y.toDouble())
          : null,
    );
  }

  @override
  Future<void> animate() => _channel.invokeMethod<void>('animate');

  @override
  Future<void> startDrag() => _channel.invokeMethod<void>('startDrag');
}
