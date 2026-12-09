import 'package:flutter/foundation.dart';

/// Passes on the notifications of [source], but at most one per
/// [minInterval] of data time (from [clockMs], e.g. the newest sample's
/// timestamp), and none while [visible] is false.
///
/// Redrawing costs far more than sampling: a chart over 15 minutes moves by
/// a pixel only every second or so, and a page that isn't shown needn't be
/// rebuilt at all. What is held back shows with the next notification that
/// passes, which the next samples bring.
class UpdateGate extends ChangeNotifier {
  UpdateGate(this.source, {required this.clockMs}) {
    source.addListener(_onSource);
  }

  final Listenable source;

  /// The data time now, in milliseconds; `null` while there is none.
  final int? Function() clockMs;

  Duration _minInterval = Duration.zero;
  bool _visible = true;
  int? _lastMs;

  /// Least data time between two notifications passed on; zero passes every
  /// one.
  Duration get minInterval => _minInterval;
  set minInterval(Duration value) {
    if (value == _minInterval) return;
    _minInterval = value;
    _lastMs = null;
  }

  /// Whether the listeners are shown; while not, nothing is passed on. Set
  /// it in a build of the listeners: that rebuild shows what was held back.
  bool get visible => _visible;
  set visible(bool value) {
    if (value == _visible) return;
    _visible = value;
    _lastMs = null;
  }

  void _onSource() {
    if (!_visible) return;
    final now = clockMs();
    final last = _lastMs;
    if (now != null &&
        last != null &&
        now >= last &&
        now - last < _minInterval.inMilliseconds) {
      return;
    }
    _lastMs = now;
    notifyListeners();
  }

  @override
  void dispose() {
    source.removeListener(_onSource);
    super.dispose();
  }
}

/// How often a chart over [range] needs redrawing: about when its newest
/// point has moved by a pixel on a typical chart width, but at least once a
/// second (the tiles show current values too). Short ranges redraw with
/// every sample.
Duration redrawInterval(Duration range) {
  const typicalChartWidth = 600;
  const fastest = Duration(milliseconds: 150);
  const slowest = Duration(seconds: 1);
  final perPixel = range ~/ typicalChartWidth;
  if (perPixel < fastest) return Duration.zero;
  return perPixel > slowest ? slowest : perPixel;
}
