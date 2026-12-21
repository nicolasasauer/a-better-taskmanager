import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/sensors.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'design.dart';

/// What [place] is called.
String placeLabel(AppLocalizations l10n, SensorPlace place) => switch (place) {
  SensorPlace.cpu => l10n.placeCpu,
  SensorPlace.gpu => l10n.placeGpu,
  SensorPlace.drive => l10n.placeDrive,
  SensorPlace.battery => l10n.placeBattery,
  SensorPlace.system => l10n.placeSystem,
  SensorPlace.wireless => l10n.placeWireless,
  SensorPlace.other => l10n.placeOther,
};

/// A chip's id as a person reads it: the driver's name for hwmon chips
/// (`nvme`, `acpitz`), the zone's name for thermal zones.
String shortChip(String chip) {
  final at = chip.indexOf('@');
  if (at < 0) return chip;
  // Windows' ACPI zones: `acpi@\_TZ.TZ00` – the zone says more.
  return chip.startsWith('acpi@')
      ? chip.substring(at + 1)
      : chip.substring(0, at);
}

/// The label of the temperature line [key] (see [temperatureKey]): what it
/// measures, and – where [keys] has several of that kind – which one (a
/// drive's model, else the chip).
String temperatureLabel(
  AppLocalizations l10n,
  String key, {
  String? model,
  Iterable<String> keys = const [],
}) {
  final place = placeOfKey(key);
  if (place == null) return key;
  final base = placeLabel(l10n, place);
  final several = keys.where((k) => placeOfKey(k) == place).length > 1;
  final which =
      model ??
      (several || place == SensorPlace.other
          ? shortChip(chipOfKey(key))
          : null);
  return which == null || which.isEmpty ? base : '$base · $which';
}

/// The label of the fan with [id] (`chip:number`).
String fanLabel(AppLocalizations l10n, String id, {String label = ''}) {
  if (label.isNotEmpty) return label;
  final number = id.substring(id.lastIndexOf(':') + 1);
  return l10n.fanNumber(number);
}

String batteryStateLabel(AppLocalizations l10n, BatteryChargeState state) =>
    switch (state) {
      BatteryChargeState.charging => l10n.batteryCharging,
      BatteryChargeState.discharging => l10n.batteryDischarging,
      BatteryChargeState.full => l10n.batteryFull,
      BatteryChargeState.notCharging => l10n.batteryNotCharging,
      BatteryChargeState.unknown => l10n.batteryUnknown,
    };

/// The battery's power in words: into it while charging, drawn from it
/// otherwise. `null` where unknown or nothing flows.
String? batteryPowerLabel(
  AppLocalizations l10n,
  BatterySample b,
  String locale,
) {
  final w = b.powerWatts;
  if (w == null || w <= 0) return null;
  final watts = formatWatts(w, locale);
  return b.state == BatteryChargeState.charging
      ? l10n.batteryPowerIn(watts)
      : l10n.batteryPowerOut(watts);
}

/// Value and detail of the overview's sensor tile: the CPU's (else the
/// hottest) temperature, then the clock, the battery or a fan; the detail
/// names what the value doesn't.
(String, String?) sensorTileText(
  AppLocalizations l10n,
  SensorsSample s,
  String locale,
) {
  final temp = headlineTemperature(s);
  final clock = s.cpuClock;
  final mhz = clock == null ? null : averageMhz(clock);
  final battery = s.batteries.firstOrNull;
  final fan = s.fans.isEmpty
      ? null
      : s.fans.reduce((a, b) => b.rpm > a.rpm ? b : a);
  final parts = <String>[];
  String? value;
  if (temp != null) {
    value = formatCelsius(temp.celsius, locale);
    if (temp.place != SensorPlace.cpu) {
      parts.add(placeLabel(l10n, temp.place));
    }
  }
  if (mhz != null) {
    if (value == null) {
      value = formatMhz(mhz, locale);
    } else {
      parts.add(l10n.sensorTileClock(formatMhz(mhz, locale)));
    }
  }
  if (battery != null) {
    final percent = formatPercent(battery.chargePercent, locale);
    if (value == null) {
      value = percent;
      parts.add(batteryStateLabel(l10n, battery.state));
    } else {
      // Short, so the tile keeps its height whatever the state.
      parts.add(l10n.sensorTileBattery(percent));
    }
  }
  if (fan != null && parts.length < 2) {
    final rpm = l10n.rpm(formatCount(fan.rpm, locale));
    if (value == null) {
      value = rpm;
    } else {
      parts.add(l10n.sensorTileFan(rpm));
    }
  }
  return (value ?? '–', parts.isEmpty ? null : parts.take(2).join('\n'));
}

/// The categories [s] doesn't report, in words, for "not available" hints.
/// The battery only where the computer may have one: a desktop without a
/// battery ([hasBattery] false) reports none, and that's no gap.
List<String> missingSensors(
  AppLocalizations l10n,
  SensorsSample? s, {
  bool? hasBattery,
}) => [
  if (s == null || s.temperatures.isEmpty) l10n.missingTemperatures,
  if (s == null || s.fans.isEmpty) l10n.missingFans,
  if (s == null || s.cpuClock == null) l10n.missingClock,
  if (hasBattery != false && (s == null || s.batteries.isEmpty))
    l10n.missingBattery,
];

/// The CPU clock as rows: the average of all cores (each core on hover)
/// and the fastest core, with the highest clock where known.
List<Widget> clockRows(
  AppLocalizations l10n,
  String locale,
  CpuClockSample clock,
) {
  final avg = averageMhz(clock);
  final fastest = fastestMhz(clock);
  final max = clock.maxMhz;
  return [
    Tooltip(
      // Each core on demand: there can be dozens.
      message: [
        for (final (i, mhz) in clock.perCoreMhz.indexed)
          '${i + 1}: ${formatMhz(mhz.toDouble(), locale)}',
      ].join('\n'),
      child: SensorValueRow(
        label: l10n.clockAverage,
        value: avg == null ? '–' : formatMhz(avg, locale),
        detail: l10n.clockCores(clock.perCoreMhz.length),
      ),
    ),
    SensorValueRow(
      label: l10n.clockFastest,
      value: fastest == null
          ? '–'
          : max == null
          ? formatMhz(fastest, locale)
          : l10n.clockOfMax(
              formatMhz(fastest, locale),
              formatMhz(max.toDouble(), locale),
            ),
    ),
  ];
}

/// A graphics card's temperature and fans, as rows under its usage: the
/// same values "All sensors" shows, where one looks at the card.
class GpuSensorRows extends StatelessWidget {
  const GpuSensorRows({
    super.key,
    required this.temperatures,
    required this.fans,
  });

  final List<TemperatureSample> temperatures;
  final List<FanSample> fans;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    // Several chips (rare) say which one.
    final byChip = <String, List<TemperatureSample>>{};
    for (final t in temperatures) {
      (byChip[t.chip] ??= []).add(t);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: chip, value: sensors) in byChip.entries)
          TemperatureChipRow(
            label: byChip.length > 1
                ? '${l10n.sensorTemperature} · ${shortChip(chip)}'
                : l10n.sensorTemperature,
            sensors: sensors,
          ),
        for (final f in fans)
          Tooltip(
            // A fan at rest is the card's fan stop, not a fault.
            message: l10n.fansHint,
            constraints: const BoxConstraints(maxWidth: 320),
            child: SensorValueRow(
              label: fans.length > 1 ? fanLabel(l10n, f.id) : l10n.sensorFan,
              value: l10n.rpm(formatCount(f.rpm, locale)),
            ),
          ),
      ],
    );
  }
}

/// The CPU's own sensors on the CPU page: its temperature and clock, the
/// same values "All sensors" shows; says so where the temperature isn't
/// reported (Windows without a driver), with the way to why.
class CpuSensorsCard extends StatelessWidget {
  const CpuSensorsCard({
    super.key,
    required this.sensors,
    this.onOpenCapabilities,
  });

  final SensorsSample? sensors;
  final VoidCallback? onOpenCapabilities;

  /// Whether [sensors] has anything of the CPU's to show.
  static bool hasAny(SensorsSample? sensors) =>
      sensors?.cpuClock != null || cpuTemperatures(sensors).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final chips = cpuTemperatures(sensors);
    final clock = sensors?.cpuClock;
    return Card(
      key: const Key('cpu-sensors'),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.cpuSensorsTitle, style: text.titleSmall),
            const SizedBox(height: Space.sm),
            for (final MapEntry(key: chip, value: list) in chips.entries)
              TemperatureChipRow(
                label: chips.length > 1
                    ? '${l10n.sensorTemperature} · ${shortChip(chip)}'
                    : l10n.sensorTemperature,
                sensors: list,
              ),
            if (clock != null) ...clockRows(l10n, locale, clock),
            if (chips.isEmpty) ...[
              const SizedBox(height: Space.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: muted?.color),
                  const SizedBox(width: Space.iconGap),
                  Expanded(
                    child: Text(
                      l10n.sensorsNotReportedShort(l10n.missingCpuTemperature),
                      style: muted,
                    ),
                  ),
                ],
              ),
              if (onOpenCapabilities != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16),
                  child: TextButton.icon(
                    key: const Key('cpu-sensors-capabilities'),
                    onPressed: onOpenCapabilities,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.arrow_forward, size: 16),
                    label: Text(l10n.sensorsWhyLink(l10n.capTitle)),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Every sensor with its current value, grouped by what it measures; and
/// what this computer doesn't report, so nothing just looks empty.
class SensorsCard extends StatelessWidget {
  const SensorsCard({
    super.key,
    required this.sensors,
    required this.color,
    this.onOpenCapabilities,
    this.hasBattery,
  });

  /// Whether the computer has a battery; `false` leaves it out of what is
  /// "not reported", `null` (unknown) keeps it.
  final bool? hasBattery;

  /// `null` before the first reading.
  final SensorsSample? sensors;
  final Color color;

  /// Opens "What works on this computer", which says why sensors are
  /// missing; `null` where it can't be opened from here.
  final VoidCallback? onOpenCapabilities;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final s = sensors;
    final missing = missingSensors(l10n, s, hasBattery: hasBattery);
    final sections = <Widget>[];

    void section(String title, List<Widget> children) {
      sections
        ..add(const SizedBox(height: Space.md))
        ..add(Text(title, style: text.labelLarge))
        ..add(const SizedBox(height: Space.xs))
        ..addAll(children);
    }

    if (s != null && s.temperatures.isNotEmpty) {
      // One row per chip, its sensors side by side (a CPU has many).
      final chips = <String, List<TemperatureSample>>{};
      for (final t in s.temperatures) {
        (chips[temperatureKey(t.place, t.chip)] ??= []).add(t);
      }
      final keys = chips.keys.toList()
        ..sort((a, b) {
          final pa = placeOfKey(a)!.index, pb = placeOfKey(b)!.index;
          return pa != pb ? pa.compareTo(pb) : a.compareTo(b);
        });
      section(l10n.temperaturesTitle, [
        for (final key in keys)
          TemperatureChipRow(
            label: temperatureLabel(
              l10n,
              key,
              model: chips[key]!.first.model,
              keys: keys,
            ),
            sensors: chips[key]!,
          ),
      ]);
    }
    if (s?.cpuClock case final clock?) {
      section(l10n.clockTitle, clockRows(l10n, locale, clock));
    }
    if (s != null && s.fans.isNotEmpty) {
      section(l10n.fansTitle, [
        for (final f in s.fans)
          SensorValueRow(
            label: fanLabel(l10n, f.id, label: f.label),
            value: l10n.rpm(formatCount(f.rpm, locale)),
          ),
      ]);
    }
    if (s != null && s.batteries.isNotEmpty) {
      section(l10n.batteryTitle, [
        for (final b in s.batteries) _BatteryRow(battery: b, color: color),
      ]);
    }

    return Card(
      key: const Key('sensors'),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.sensorsCardTitle, style: text.titleSmall),
            ...sections,
            if (missing.length == (hasBattery == false ? 3 : 4)) ...[
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: muted?.color),
                  const SizedBox(width: Space.iconGap),
                  Expanded(child: Text(l10n.sensorsNone, style: muted)),
                ],
              ),
            ] else if (missing.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 16, color: muted?.color),
                  const SizedBox(width: Space.iconGap),
                  Expanded(
                    child: Text(
                      onOpenCapabilities == null
                          ? l10n.sensorsNotReported(missing.join(', '))
                          : l10n.sensorsNotReportedShort(missing.join(', ')),
                      style: muted,
                    ),
                  ),
                ],
              ),
            ],
            // Straight to the page that says why.
            if (missing.isNotEmpty && onOpenCapabilities != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: TextButton.icon(
                  key: const Key('sensors-capabilities'),
                  onPressed: onOpenCapabilities,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.arrow_forward, size: 16),
                  label: Text(l10n.sensorsWhyLink(l10n.capTitle)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A label and its value on one line; the label gives way on narrow
/// windows.
class SensorValueRow extends StatelessWidget {
  const SensorValueRow({
    super.key,
    required this.label,
    required this.value,
    this.detail,
  });

  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xxs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              detail == null ? label : '$label · $detail',
              style: text.bodyMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Space.sm),
          Text(value, style: numberStyle(text.bodyMedium)),
        ],
      ),
    );
  }
}

/// A chip's sensors: its name and its (hottest) value on the right, as for
/// every chip; a chip with several sensors lists each below. Warm and hot
/// values say so in words and with an icon, not by colour alone.
class TemperatureChipRow extends StatelessWidget {
  const TemperatureChipRow({
    super.key,
    required this.label,
    required this.sensors,
  });

  final String label;
  final List<TemperatureSample> sensors;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget reading(TemperatureSample t, {bool named = false}) {
      final warmth = warmthOf(t);
      final limits = switch ((t.highCelsius, t.criticalCelsius)) {
        (final h?, final c?) => l10n.temperatureLimits(
          formatCelsius(h, locale),
          formatCelsius(c, locale),
        ),
        (null, final c?) => l10n.temperatureCritical(formatCelsius(c, locale)),
        _ => null,
      };
      final (icon, color, word) = switch (warmth) {
        Warmth.normal => (null, null, null),
        Warmth.warm => (
          Icons.warning_amber_rounded,
          ToneColors.of(context, Tone.warning),
          l10n.warmthWarm,
        ),
        Warmth.hot => (
          Icons.local_fire_department,
          ToneColors.of(context, Tone.critical),
          l10n.warmthHot,
        ),
      };
      final value = Text.rich(
        TextSpan(
          children: [
            if (named && t.label.isNotEmpty)
              TextSpan(text: '${t.label} ', style: muted),
            if (icon != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(right: Space.xxs),
                  child: Icon(icon, size: 14, color: color),
                ),
              ),
            TextSpan(
              text: formatCelsius(t.celsius, locale),
              style: numberStyle(text.bodyMedium),
            ),
            if (word != null) TextSpan(text: ' $word', style: muted),
          ],
        ),
      );
      return limits == null ? value : Tooltip(message: limits, child: value);
    }

    final single = sensors.length == 1;
    // A thermal zone's label repeats its name.
    final ownLabel =
        single &&
            sensors.single.label.isNotEmpty &&
            sensors.single.label != shortChip(sensors.single.chip)
        ? sensors.single.label
        : null;
    final hottest = sensors.reduce((a, b) => b.celsius > a.celsius ? b : a);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ownLabel == null ? label : '$label · $ownLabel',
                  style: text.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: Space.sm),
              reading(hottest),
            ],
          ),
          if (!single) ...[
            const SizedBox(height: Space.xxs),
            DefaultTextStyle.merge(
              style: muted,
              child: Wrap(
                spacing: Space.lg,
                runSpacing: Space.xxs,
                children: [for (final t in sensors) reading(t, named: true)],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BatteryRow extends StatelessWidget {
  const _BatteryRow({required this.battery, required this.color});

  final BatterySample battery;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme;
    final b = battery;
    final health = b.healthPercent;
    final details = [
      batteryStateLabel(l10n, b.state),
      ?batteryPowerLabel(l10n, b, locale),
      if (health != null) l10n.batteryHealth(formatPercent(health, locale)),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(switch (b.state) {
                BatteryChargeState.charging => Icons.battery_charging_full,
                BatteryChargeState.full => Icons.battery_full,
                _ => Icons.battery_std,
              }, size: 16),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  b.model ?? l10n.batteryTitle,
                  style: text.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                formatPercent(b.chargePercent, locale),
                style: numberStyle(text.bodyMedium),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          ClipRRect(
            borderRadius: Radii.small,
            child: LinearProgressIndicator(
              value: b.chargePercent / 100,
              minHeight: 6,
              color: color,
            ),
          ),
          const SizedBox(height: Space.xxs),
          Tooltip(
            message: l10n.batteryHealthHint,
            child: Text(details, style: text.bodySmall),
          ),
        ],
      ),
    );
  }
}
