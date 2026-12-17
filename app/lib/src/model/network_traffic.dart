import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'app_stacks.dart';
import 'monitor_controller.dart' show ChartPoint;

/// What one app (or, with a `null` [name], all other apps together)
/// received and sent over a span, in bytes.
@immutable
class AppTraffic {
  const AppTraffic(this.name, this.received, this.sent);

  final String? name;
  final double received;
  final double sent;

  double get total => received + sent;

  @override
  bool operator ==(Object other) =>
      other is AppTraffic &&
      other.name == name &&
      other.received == received &&
      other.sent == sent;

  @override
  int get hashCode => Object.hash(name, received, sent);

  @override
  String toString() => 'AppTraffic($name, $received, $sent)';
}

/// How long each of [timestampsMs] stands for, in milliseconds.
///
/// A rate stands for the time to the next moment ([forward]: the history's
/// spans start at their timestamp) or since the one before (the live
/// process lists are averages over the time before them). A gap longer
/// than twice the usual step (the app or computer wasn't running) counts
/// as one usual step only.
List<double> momentLengths(List<int> timestampsMs, {required bool forward}) {
  final n = timestampsMs.length;
  if (n == 0) return const [];
  if (n == 1) return const [1000];
  final steps = [
    for (var i = 1; i < n; i++) (timestampsMs[i] - timestampsMs[i - 1]),
  ]..sort();
  final usual = math.max(1, steps[steps.length ~/ 2]).toDouble();
  double step(int a, int b) {
    final d = (timestampsMs[b] - timestampsMs[a]).toDouble();
    return d > 2 * usual ? usual : d;
  }

  return [
    for (var i = 0; i < n; i++)
      forward
          ? (i + 1 < n ? step(i, i + 1) : usual)
          : (i > 0 ? step(i - 1, i) : usual),
  ];
}

/// The bytes behind [rates] (bytes per second) from [fromMs] to [toMs].
double bytesOf(
  List<ChartPoint> rates, {
  required int fromMs,
  required int toMs,
  required bool forward,
}) {
  final lengths = momentLengths([
    for (final p in rates) p.timestampMs,
  ], forward: forward);
  var sum = 0.0;
  for (var i = 0; i < rates.length; i++) {
    final p = rates[i];
    if (p.timestampMs < fromMs || p.timestampMs > toMs || p.value.isNaN) {
      continue;
    }
    sum += p.value * lengths[i] / 1000;
  }
  return sum;
}

/// What each app of the stacks of download ([received]) and upload
/// ([sent]) rates moved from [fromMs] to [toMs], the most first, the
/// other apps together (a `null` name) last; apps without traffic are
/// left out. See [momentLengths] for [forward].
List<AppTraffic> trafficOf(
  AppStack received,
  AppStack sent, {
  required int fromMs,
  required int toMs,
  required bool forward,
}) {
  final names = <String, String>{};
  final rx = <String?, double>{};
  final tx = <String?, double>{};
  void add(AppStack stack, Map<String?, double> into) {
    final lengths = momentLengths(stack.timestampsMs, forward: forward);
    for (var i = 0; i < stack.timestampsMs.length; i++) {
      final t = stack.timestampsMs[i];
      if (t < fromMs || t > toMs) continue;
      final seconds = lengths[i] / 1000;
      for (final (a, key) in stack.keys.indexed) {
        names[key] ??= stack.names[a];
        into[key] = (into[key] ?? 0) + stack.values[a][i] * seconds;
      }
      into[null] = (into[null] ?? 0) + stack.other[i] * seconds;
    }
  }

  add(received, rx);
  add(sent, tx);
  final apps = [
    for (final key in {...names.keys})
      AppTraffic(names[key], rx[key] ?? 0, tx[key] ?? 0),
  ]..removeWhere((a) => a.total <= 0);
  apps.sort((a, b) {
    final byTotal = b.total.compareTo(a.total);
    return byTotal != 0 ? byTotal : a.name!.compareTo(b.name!);
  });
  final other = AppTraffic(null, rx[null] ?? 0, tx[null] ?? 0);
  return [...apps, if (other.total > 0) other];
}

/// The apps of the stacks of download and upload at moment [timestampMs]
/// (within the stacks' tolerance): each app's rates, the most first, the
/// other apps together (a `null` name) last; `null` if neither stack has
/// a moment near.
List<AppTraffic>? trafficAt(
  AppStack received,
  AppStack sent,
  int timestampMs, {
  int tolerance = 5000,
}) {
  final i = received.indexAt(timestampMs, tolerance: tolerance);
  final j = sent.indexAt(timestampMs, tolerance: tolerance);
  if (i == null && j == null) return null;
  final rx = <String?, (String?, double)>{};
  final tx = <String?, (String?, double)>{};
  if (i != null) {
    for (final (name, v) in received.layersAt(i)) {
      rx[name?.toLowerCase()] = (name, v);
    }
  }
  if (j != null) {
    for (final (name, v) in sent.layersAt(j)) {
      tx[name?.toLowerCase()] = (name, v);
    }
  }
  final apps = [
    for (final key in {...rx.keys, ...tx.keys})
      if (key != null)
        AppTraffic(
          rx[key]?.$1 ?? tx[key]?.$1,
          rx[key]?.$2 ?? 0,
          tx[key]?.$2 ?? 0,
        ),
  ]..removeWhere((a) => a.total <= 0);
  apps.sort((a, b) {
    final byTotal = b.total.compareTo(a.total);
    return byTotal != 0 ? byTotal : a.name!.compareTo(b.name!);
  });
  final other = AppTraffic(null, rx[null]?.$2 ?? 0, tx[null]?.$2 ?? 0);
  return [...apps, if (other.total > 0) other];
}
