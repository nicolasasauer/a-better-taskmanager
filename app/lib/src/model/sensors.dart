import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';

/// What the sensors said at one moment.
@immutable
class SensorPoint {
  const SensorPoint(this.timestampMs, this.sensors);

  final int timestampMs;
  final SensorsSample sensors;
}

/// Key of a chip's temperature line: where it measures, a NUL and the
/// chip's id – as the history stores it (`temperature_key` in Rust).
String temperatureKey(SensorPlace place, String chip) =>
    '${place.name}\u0000$chip';

/// Where the temperature line [key] measures, or `null` for a key that
/// isn't one (the folded "other" line).
SensorPlace? placeOfKey(String key) {
  final i = key.indexOf('\u0000');
  if (i < 0) return null;
  final name = key.substring(0, i);
  return SensorPlace.values.where((p) => p.name == name).firstOrNull;
}

/// The chip's id in the temperature line [key].
String chipOfKey(String key) {
  final i = key.indexOf('\u0000');
  return i < 0 ? key : key.substring(i + 1);
}

/// One chip's hottest sensor: a CPU can have one sensor per core, and the
/// chart and history keep one line per chip.
@immutable
class ChipTemperature {
  const ChipTemperature(
    this.key,
    this.place,
    this.chip,
    this.model,
    this.celsius,
  );

  final String key;
  final SensorPlace place;
  final String chip;
  final String? model;
  final double celsius;
}

/// The hottest sensor of each chip in [sensors], ordered by place and chip
/// (as the history stores them).
List<ChipTemperature> hottestPerChip(SensorsSample sensors) {
  final byChip = <String, ChipTemperature>{};
  for (final t in sensors.temperatures) {
    final key = temperatureKey(t.place, t.chip);
    final known = byChip[key];
    if (known == null || t.celsius > known.celsius) {
      byChip[key] = ChipTemperature(key, t.place, t.chip, t.model, t.celsius);
    }
  }
  return byChip.values.toList()..sort((a, b) {
    final byPlace = a.place.index.compareTo(b.place.index);
    return byPlace != 0 ? byPlace : a.chip.compareTo(b.chip);
  });
}

/// The hottest temperature of the CPU, else of any sensor: what the
/// overview tile shows.
TemperatureSample? headlineTemperature(SensorsSample sensors) {
  TemperatureSample? cpu;
  TemperatureSample? any;
  for (final t in sensors.temperatures) {
    if (t.place == SensorPlace.cpu && t.celsius > (cpu?.celsius ?? -1)) cpu = t;
    if (t.celsius > (any?.celsius ?? -1)) any = t;
  }
  return cpu ?? any;
}

/// Average clock over all cores, in MHz.
double? averageMhz(CpuClockSample clock) => clock.perCoreMhz.isEmpty
    ? null
    : clock.perCoreMhz.fold(0, (sum, v) => sum + v) / clock.perCoreMhz.length;

/// The fastest core's clock, in MHz.
double? fastestMhz(CpuClockSample clock) => clock.perCoreMhz.isEmpty
    ? null
    : clock.perCoreMhz.reduce(math.max).toDouble();

/// Keys of the two CPU clock lines, as the history stores them.
const clockAverageKey = 'average';
const clockFastestKey = 'fastest';

/// Whether [sensors] has anything to show at all.
bool hasAnySensor(SensorsSample sensors) =>
    sensors.temperatures.isNotEmpty ||
    sensors.fans.isNotEmpty ||
    sensors.cpuClock != null ||
    sensors.batteries.isNotEmpty;

/// How warm a temperature is for what it measures: below [warm] normal,
/// from [hot] hot. Uses the chip's own limits where it reports them.
enum Warmth { normal, warm, hot }

Warmth warmthOf(TemperatureSample t) {
  final (warm, hot) = switch (t.place) {
    // CPUs and GPUs run hot by design; drives and batteries don't.
    SensorPlace.cpu || SensorPlace.gpu => (80.0, 95.0),
    SensorPlace.drive => (60.0, 70.0),
    SensorPlace.battery => (45.0, 55.0),
    _ => (70.0, 85.0),
  };
  final high = t.highCelsius;
  final critical = t.criticalCelsius;
  if (critical != null && t.celsius >= critical - 5) return Warmth.hot;
  if (high != null && t.celsius >= high) return Warmth.hot;
  if (t.celsius >= hot) return Warmth.hot;
  if (t.celsius >= warm) return Warmth.warm;
  return Warmth.normal;
}

/// The temperatures and fans of each graphics card in [gpus], by the
/// card's id; sensors no card claims are left out.
///
/// Windows names a card's sensors after the card (`gpu@<name>`, a second
/// card of the same name `gpu@<name> #2`); Linux after the device its chip
/// sits on (`amdgpu@0000:03:00.0`, the card's id) – or, with one chip of
/// a kind, not at all, which only tells where there is one card.
({
  Map<String, List<TemperatureSample>> temperatures,
  Map<String, List<FanSample>> fans,
})
gpuSensorsByCard(List<GpuSample> gpus, SensorsSample? sensors) {
  final temperatures = <String, List<TemperatureSample>>{};
  final fans = <String, List<FanSample>>{};
  if (sensors == null || gpus.isEmpty) {
    return (temperatures: temperatures, fans: fans);
  }
  // The chip a fan belongs to: its id is `chip:number`.
  String fanChip(FanSample f) {
    final i = f.id.lastIndexOf(':');
    return i < 0 ? f.id : f.id.substring(0, i);
  }

  final chips = {
    for (final t in sensors.temperatures)
      if (t.place == SensorPlace.gpu) t.chip,
    ...sensors.fans.map(fanChip),
  };
  final cardOf = <String, String>{};
  final names = <String>[];
  for (final g in gpus) {
    final same = names.where((n) => n == g.name).length;
    names.add(g.name);
    final byName = same == 0 ? 'gpu@${g.name}' : 'gpu@${g.name} #${same + 1}';
    for (final chip in chips) {
      if (chip == byName || (g.id.isNotEmpty && chip.endsWith('@${g.id}'))) {
        cardOf[chip] = g.id;
      }
    }
  }
  // One card and one graphics chip nobody else claims: they are the same.
  final unclaimed = {
    for (final t in sensors.temperatures)
      if (t.place == SensorPlace.gpu && !cardOf.containsKey(t.chip)) t.chip,
  };
  if (gpus.length == 1 && cardOf.isEmpty && unclaimed.length == 1) {
    cardOf[unclaimed.single] = gpus.single.id;
  }
  for (final t in sensors.temperatures) {
    final card = t.place == SensorPlace.gpu ? cardOf[t.chip] : null;
    if (card != null) (temperatures[card] ??= []).add(t);
  }
  for (final f in sensors.fans) {
    final card = cardOf[fanChip(f)];
    if (card != null) (fans[card] ??= []).add(f);
  }
  return (temperatures: temperatures, fans: fans);
}

/// The CPU's own temperatures in [sensors], one list per chip.
Map<String, List<TemperatureSample>> cpuTemperatures(SensorsSample? sensors) {
  final chips = <String, List<TemperatureSample>>{};
  for (final t in sensors?.temperatures ?? const <TemperatureSample>[]) {
    if (t.place == SensorPlace.cpu) (chips[t.chip] ??= []).add(t);
  }
  return chips;
}
