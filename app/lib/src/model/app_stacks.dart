import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// How many apps a stacked chart shows on their own; the rest is "Other".
const stackedApps = 5;

/// How much more a challenger must have used than an app already shown
/// before it takes that app's place in the top [stackedApps]: a quarter.
/// Scrolling or zooming a little then doesn't swap apps back and forth.
const stackKeepMargin = 0.25;

/// The [count] apps with the highest [totals] (keyed by lower-case program
/// name), bottom of the stack first.
///
/// Hysteresis: an app of [previous] (the apps shown so far, in their
/// order) counts as if it had used [keepMargin] more, so it is only
/// replaced by an app that clearly used more. Apps that stay keep their
/// place; a newcomer takes the place of the app it replaced, and further
/// newcomers go on top, busiest first. Apps with nothing are left out.
List<String> pickTopApps(
  Map<String, double> totals, {
  List<String> previous = const [],
  int count = stackedApps,
  double keepMargin = stackKeepMargin,
}) {
  final shown = previous.toSet();
  double score(String key) =>
      (totals[key] ?? 0) * (shown.contains(key) ? 1 + keepMargin : 1);
  final ranked =
      [
        for (final e in totals.entries)
          if (e.value > 0) e.key,
      ]..sort((a, b) {
        final byScore = score(b).compareTo(score(a));
        return byScore != 0 ? byScore : a.compareTo(b);
      });
  final chosen = ranked.take(count).toSet();
  final newcomers = [
    for (final key in ranked.take(count))
      if (!shown.contains(key)) key,
  ];
  final result = <String>[];
  var next = 0;
  for (final key in previous) {
    if (chosen.contains(key)) {
      result.add(key);
    } else if (next < newcomers.length) {
      result.add(newcomers[next++]);
    }
  }
  result.addAll(newcomers.skip(next));
  return result;
}

/// Load per app over time, ready to be stacked: the chosen apps (bottom
/// first) with one value each per moment, and everything else as [other].
@immutable
class AppStack {
  const AppStack({
    required this.timestampsMs,
    required this.keys,
    required this.names,
    required this.values,
    required this.other,
    this.unattributed,
  });

  static final empty = AppStack(
    timestampsMs: Int64List(0),
    keys: const [],
    names: const [],
    values: const [],
    other: Float64List(0),
  );

  /// The moments, oldest first.
  final Int64List timestampsMs;

  /// The apps shown on their own, bottom of the stack first: lower-case
  /// [keys] (for comparing) and [names] as seen (for showing).
  final List<String> keys;
  final List<String> names;

  /// One list per app in [keys], one value per moment.
  final List<Float64List> values;

  /// All other apps added up, one value per moment.
  final Float64List other;

  /// The load no process accounts for (the total above the apps and
  /// "Other"), one value per moment; drawn on top of "Other" where set.
  final Float64List? unattributed;

  /// This stack with [unattributed] on top: per moment, what [totalOver]
  /// leaves over the apps and "Other". [totalOver] gives the chart's total
  /// averaged over the span a moment's values cover (from the moment
  /// before, exclusive, to its own), if known: the total may be read far
  /// more often than the process lists, which are averages over their
  /// span, so only the same span compares.
  AppStack withUnattributed(
    double? Function(int fromMs, int toMs) totalOver, {
    int firstSpanMs = 1000,
  }) {
    final n = timestampsMs.length;
    final rest = Float64List(n);
    for (var i = 0; i < n; i++) {
      final to = timestampsMs[i];
      final total = totalOver(
        i > 0 ? timestampsMs[i - 1] : to - firstSpanMs,
        to,
      );
      if (total == null) continue;
      var sum = other[i];
      for (final v in values) {
        sum += v[i];
      }
      rest[i] = math.max(0, total - sum);
    }
    return AppStack(
      timestampsMs: timestampsMs,
      keys: keys,
      names: names,
      values: values,
      other: other,
      unattributed: rest,
    );
  }

  bool get isEmpty => timestampsMs.isEmpty;

  /// This stack at the moments of a finer total ([timestampsMs] with
  /// [totals]): at each, the layers keep their shares of the process list
  /// that covers it (the first at or after it) and are scaled to add up
  /// to the total, so the stack ends exactly at the total line. Moments
  /// after the newest list keep its shares, so the areas run on with the
  /// line instead of leaving a gap until the next list; moments before
  /// the first list are left out. Load no list explains goes to
  /// [unattributed] (all of it where a list is empty).
  AppStack scaledTo(Int64List timestampsMs, List<double> totals) {
    final n = this.timestampsMs.length;
    if (n == 0) return this;
    final firstMs = this.timestampsMs.first - 1000;
    final ts = <int>[];
    final picked = <int>[];
    final scale = <double>[];
    var frame = 0;
    for (var j = 0; j < timestampsMs.length; j++) {
      final t = timestampsMs[j];
      if (t < firstMs || totals[j].isNaN) continue;
      while (frame < n - 1 && this.timestampsMs[frame] < t) {
        frame++;
      }
      var sum = other[frame] + (unattributed?[frame] ?? 0);
      for (final v in values) {
        sum += v[frame];
      }
      ts.add(t);
      picked.add(frame);
      scale.add(sum > 0 ? math.max(0, totals[j]) / sum : double.nan);
    }
    final shown = [
      for (var j = 0; j < timestampsMs.length; j++)
        if (!(timestampsMs[j] < firstMs || totals[j].isNaN))
          math.max(0.0, totals[j]),
    ];
    Float64List layer(Float64List source) => Float64List.fromList([
      for (var k = 0; k < ts.length; k++)
        scale[k].isNaN ? 0 : source[picked[k]] * scale[k],
    ]);
    // Nothing listed at a moment: all of its total is unexplained.
    final rest = Float64List.fromList([
      for (var k = 0; k < ts.length; k++)
        scale[k].isNaN ? shown[k] : (unattributed?[picked[k]] ?? 0) * scale[k],
    ]);
    return AppStack(
      timestampsMs: Int64List.fromList(ts),
      keys: keys,
      names: names,
      values: [for (final v in values) layer(v)],
      other: layer(other),
      unattributed: rest,
    );
  }

  /// The index of the moment closest to [timestampMs], or `null` if there
  /// is none within [tolerance] milliseconds.
  int? indexAt(int timestampMs, {int tolerance = 5000}) {
    if (timestampsMs.isEmpty) return null;
    var lo = 0;
    var hi = timestampsMs.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (timestampsMs[mid] < timestampMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    var best = lo.clamp(0, timestampsMs.length - 1);
    if (lo > 0 &&
        (timestampMs - timestampsMs[lo - 1]).abs() <
            (timestampsMs[best] - timestampMs).abs()) {
      best = lo - 1;
    }
    return (timestampsMs[best] - timestampMs).abs() <= tolerance ? best : null;
  }

  /// The layers at moment [i] as drawn from the top down: "Other" (a
  /// `null` name, on top of the apps), then the apps – the order a tooltip
  /// lists them in.
  List<(String?, double)> layersAt(int i) => [
    (null, other[i]),
    for (var a = keys.length - 1; a >= 0; a--) (names[a], values[a][i]),
  ];

  /// Builds the stack from per-app values at [timestampsMs]: [apps] maps a
  /// lower-case key to the name shown and one value per moment; [rest]
  /// (if given) is load already summed up outside the apps. The top apps
  /// are chosen by their total over the moments from [fromMs] to [toMs]
  /// (all moments without them), see [pickTopApps] – or, with [keys],
  /// are those apps (lower case, bottom first), e.g. to stack download and
  /// upload with the same apps.
  factory AppStack.of({
    required Int64List timestampsMs,
    required Map<String, (String, List<double>)> apps,
    List<double>? rest,
    List<String> previous = const [],
    List<String>? keys,
    int? fromMs,
    int? toMs,
    int count = stackedApps,
  }) {
    final n = timestampsMs.length;
    final totals = <String, double>{};
    for (final MapEntry(:key, value: (_, values)) in apps.entries) {
      var sum = 0.0;
      for (var i = 0; i < n; i++) {
        final t = timestampsMs[i];
        if ((fromMs == null || t >= fromMs) && (toMs == null || t <= toMs)) {
          sum += values[i];
        }
      }
      totals[key] = sum;
    }
    keys = [
      for (final k
          in keys ?? pickTopApps(totals, previous: previous, count: count))
        if (apps.containsKey(k)) k,
    ];
    final other = Float64List(n);
    if (rest != null) {
      for (var i = 0; i < n; i++) {
        other[i] = rest[i];
      }
    }
    final chosen = keys.toSet();
    for (final MapEntry(:key, value: (_, values)) in apps.entries) {
      if (chosen.contains(key)) continue;
      for (var i = 0; i < n; i++) {
        other[i] += values[i];
      }
    }
    return AppStack(
      timestampsMs: timestampsMs,
      keys: keys,
      names: [for (final k in keys) apps[k]!.$1],
      values: [for (final k in keys) Float64List.fromList(apps[k]!.$2)],
      other: other,
    );
  }
}

/// Per-app sums of one process list, kept for stacking (see
/// [LiveAppStacks]).
class _AppFrame {
  _AppFrame(this.timestampMs, this.apps, this.values);

  final int timestampMs;

  /// Indices into [LiveAppStacks]'s app table.
  final Int32List apps;

  /// One list per metric, one value per app.
  final List<Float64List> values;
}

/// The process lists in memory, added up per app as they arrive, so a
/// stacked chart only has to sum up apps, not processes, and only when the
/// lists in view change (about once a second), not on every redraw.
///
/// Metrics are numbered by the caller (e.g. CPU, memory, disk, GPU).
class LiveAppStacks {
  LiveAppStacks({required this.metrics});

  /// How many values each process has.
  final int metrics;

  final List<_AppFrame> _frames = [];
  final Map<String, int> _ids = {};
  final List<String> _names = [];

  /// The last stack built per metric, and what it was built from.
  final Map<int, (Object, AppStack)> _cache = {};

  int get length => _frames.length;

  /// Adds the process list taken at [timestampMs]: each process's program
  /// [names] and its [values] (one list per metric, one value per process).
  void add(int timestampMs, List<String> names, List<List<double>> values) {
    if (_frames.isNotEmpty && timestampMs < _frames.last.timestampMs) return;
    final index = <int, int>{};
    final ids = <int>[];
    final sums = [for (var m = 0; m < metrics; m++) <double>[]];
    for (var p = 0; p < names.length; p++) {
      final id = _idOf(names[p]);
      var slot = index[id];
      if (slot == null) {
        slot = ids.length;
        index[id] = slot;
        ids.add(id);
        for (final s in sums) {
          s.add(0);
        }
      }
      for (var m = 0; m < metrics; m++) {
        sums[m][slot] += values[m][p];
      }
    }
    _frames.add(
      _AppFrame(timestampMs, Int32List.fromList(ids), [
        for (final s in sums) Float64List.fromList(s),
      ]),
    );
  }

  /// Forgets every list and name.
  void clear() {
    _frames.clear();
    _ids.clear();
    _names.clear();
    _cache.clear();
  }

  /// Forgets the lists taken before [timestampMs].
  void dropBefore(int timestampMs) {
    var n = 0;
    while (n < _frames.length && _frames[n].timestampMs < timestampMs) {
      n++;
    }
    if (n > 0) _frames.removeRange(0, n);
  }

  int _idOf(String name) {
    final key = name.toLowerCase();
    final known = _ids[key];
    if (known != null) return known;
    _ids[key] = _names.length;
    _names.add(name);
    return _names.length - 1;
  }

  int _lowerBound(int ms) {
    var lo = 0;
    var hi = _frames.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_frames[mid].timestampMs < ms) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// The apps with the most of [metrics] added up over the lists from
  /// [fromMs] to [toMs], bottom of the stack first (see [pickTopApps]).
  List<String> topApps(
    List<int> metrics,
    int fromMs,
    int toMs, {
    List<String> previous = const [],
    int count = stackedApps,
  }) {
    final totals = Float64List(_names.length);
    for (var f = _lowerBound(fromMs); f < _frames.length; f++) {
      final frame = _frames[f];
      if (frame.timestampMs > toMs) break;
      for (final m in metrics) {
        final values = frame.values[m];
        for (var a = 0; a < frame.apps.length; a++) {
          totals[frame.apps[a]] += values[a];
        }
      }
    }
    return pickTopApps(
      {
        for (var id = 0; id < totals.length; id++)
          if (totals[id] > 0) _names[id].toLowerCase(): totals[id],
      },
      previous: previous,
      count: count,
    );
  }

  /// The stack of [metric] for the lists from [fromMs] to [toMs] (plus
  /// one on each side, so the areas run into the chart's edges), the top
  /// apps chosen over that span with [previous] kept where close (see
  /// [pickTopApps]) – or, with [keys], those apps (lower case).
  ///
  /// The same object is returned while the lists in view, [previous] and
  /// [count] stay the same, so asking on every redraw costs a binary
  /// search.
  AppStack stack(
    int metric,
    int fromMs,
    int toMs, {
    List<String> previous = const [],
    List<String>? keys,
    int count = stackedApps,
  }) {
    final start = math.max(0, _lowerBound(fromMs) - 1);
    final end = math.min(_frames.length, _lowerBound(toMs + 1) + 1);
    if (start >= end) return AppStack.empty;
    final key = (
      _frames[start].timestampMs,
      _frames[end - 1].timestampMs,
      end - start,
      Object.hashAll(previous),
      keys == null ? null : Object.hashAll(keys),
      count,
    );
    final hit = _cache[metric];
    if (hit != null && hit.$1 == key) return hit.$2;

    final n = end - start;
    // Totals of the lists inside the span, by app id.
    final totals = Float64List(_names.length);
    for (var f = start; f < end; f++) {
      final frame = _frames[f];
      if (frame.timestampMs < fromMs || frame.timestampMs > toMs) continue;
      final values = frame.values[metric];
      for (var a = 0; a < frame.apps.length; a++) {
        totals[frame.apps[a]] += values[a];
      }
    }
    final keyed = <String, double>{
      for (var id = 0; id < totals.length; id++)
        if (totals[id] > 0) _names[id].toLowerCase(): totals[id],
    };
    final chosen = [
      for (final k
          in keys ?? pickTopApps(keyed, previous: previous, count: count))
        if (_ids.containsKey(k)) k,
    ];
    final ids = [for (final k in chosen) _ids[k]!];
    final slotOf = {for (final (i, id) in ids.indexed) id: i};
    final timestamps = Int64List(n);
    final values = [for (final _ in ids) Float64List(n)];
    final other = Float64List(n);
    for (var f = start; f < end; f++) {
      final frame = _frames[f];
      final i = f - start;
      timestamps[i] = frame.timestampMs;
      final v = frame.values[metric];
      for (var a = 0; a < frame.apps.length; a++) {
        final slot = slotOf[frame.apps[a]];
        if (slot == null) {
          other[i] += v[a];
        } else {
          values[slot][i] += v[a];
        }
      }
    }
    final stack = AppStack(
      timestampsMs: timestamps,
      keys: chosen,
      names: [for (final id in ids) _names[id]],
      values: values,
      other: other,
    );
    _cache[metric] = (key, stack);
    return stack;
  }
}
