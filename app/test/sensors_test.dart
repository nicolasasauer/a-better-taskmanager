import 'dart:async';
import 'dart:typed_data' hide Int64List;

import 'package:a_better_taskmanager/l10n/generated/app_localizations_de.dart';
import 'package:a_better_taskmanager/l10n/generated/app_localizations_en.dart';
import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/sensors.dart';
import 'package:a_better_taskmanager/src/model/storage.dart';
import 'package:a_better_taskmanager/src/model/stored_history.dart';
import 'package:a_better_taskmanager/src/rust/api/history.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/sensors_view.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:a_better_taskmanager/src/ui/capabilities_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

void main() {
  final en = AppLocalizationsEn();
  final de = AppLocalizationsDe();

  group('model', () {
    test('keeps the hottest sensor of each chip, CPU first', () {
      final chips = hottestPerChip(laptopSensors());
      expect(
        [for (final c in chips) (c.key, c.celsius)],
        [('cpu\u0000coretemp', 61.0), ('drive\u0000nvme', 41.85)],
      );
      expect(chips[1].model, 'Samsung SSD 980 PRO 1TB');
      expect(placeOfKey(chips[1].key), SensorPlace.drive);
      expect(chipOfKey(chips[1].key), 'nvme');
    });

    test('says how warm a temperature is for what it measures', () {
      expect(warmthOf(temperature('c', 70)), Warmth.normal);
      expect(warmthOf(temperature('c', 85)), Warmth.warm);
      expect(warmthOf(temperature('c', 96)), Warmth.hot);
      // A drive is hot far sooner than a CPU.
      expect(
        warmthOf(temperature('n', 72, place: SensorPlace.drive)),
        Warmth.hot,
      );
      // The chip's own limit wins.
      expect(warmthOf(temperature('c', 72, high: 70)), Warmth.hot);
    });

    test('labels lines by what they measure, and which one', () {
      final keys = [
        'drive\u0000nvme@nvme0',
        'drive\u0000nvme@nvme1',
        'cpu\u0000k10temp',
      ];
      expect(temperatureLabel(en, keys[2], keys: keys), 'CPU');
      expect(
        temperatureLabel(en, keys[0], model: 'WD Blue SN570', keys: keys),
        'Drive · WD Blue SN570',
      );
      expect(temperatureLabel(de, keys[1], keys: keys), 'Laufwerk · nvme');
      expect(temperatureLabel(en, 'system\u0000acpi@\\_TZ.TZ00'), 'System');
      expect(fanLabel(en, 'nct6798:2'), 'Fan 2');
      expect(fanLabel(de, 'nct6798:2', label: 'CPU_FAN'), 'CPU_FAN');
    });

    test('the tile shows the CPU temperature and names the rest', () {
      final (value, detail) = sensorTileText(en, laptopSensors(), 'en');
      expect(value, '61\u202f°C');
      expect(detail, 'Clock 2.77 GHz\nBattery 84%');
      // A virtual machine with only a clock.
      final (vmValue, vmDetail) = sensorTileText(
        de,
        SensorsSample(
          temperatures: const [],
          fans: const [],
          cpuClock: CpuClockSample(perCoreMhz: Uint32List.fromList([2995])),
          batteries: const [],
        ),
        'de',
      );
      expect(vmValue, '3,00 GHz');
      expect(vmDetail, isNull);
    });

    test('stored spans: the hottest line at each moment, with its peak', () {
      final series = StoredWindow(
        fromMs: 0,
        toMs: 120000,
        points: const [],
        devices: [
          HistoryDeviceSeries(
            kind: 3,
            device: 'cpu\u0000coretemp',
            timestampsMs: Int64List.fromList([0, 60000]),
            avg: Float32List.fromList([50, 70]),
            max: Float32List.fromList([60, 90]),
          ),
          HistoryDeviceSeries(
            kind: 3,
            device: 'drive\u0000nvme',
            timestampsMs: Int64List.fromList([0, 60000]),
            avg: Float32List.fromList([55, 40]),
            max: Float32List.fromList([56, 41]),
          ),
          HistoryDeviceSeries(
            kind: 6,
            device: 'BAT0',
            label: '5B10W51867',
            timestampsMs: Int64List.fromList([0]),
            avg: Float32List.fromList([84]),
            max: Float32List.fromList([85]),
          ),
        ],
      );
      expect(series.temperatures, hasLength(2));
      expect(series.batteryCharge.single.label, '5B10W51867');
      final hottest = storedMaxOf(series.temperatures);
      expect([for (final p in hottest.average) p.value], [55, 70]);
      expect([for (final p in hottest.peak) p.value], [60, 90]);
    });
  });

  group('overview', () {
    late StreamController<SystemSample> stream;
    late MonitorController controller;

    setUp(() {
      stream = StreamController<SystemSample>();
      controller = MonitorController(stream.stream);
    });
    tearDown(() async {
      controller.dispose();
      await stream.close();
    });

    Future<void> pump(
      WidgetTester tester,
      SensorsSample? sensors, {
      Locale locale = const Locale('en'),
      Size size = const Size(1200, 1600),
      AppSettings? settings,
      bool? hasBattery,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        localizedApp(
          HomeShell(
            controller: controller,
            settings: settings ?? AppSettings.inMemory(),
            sampleInterval: const Duration(milliseconds: 100),
            onSampleIntervalChanged: (_) {},
            processActions: FakeActions(),
            storageSource: _Battery(hasBattery),
          ),
          locale: locale,
        ),
      );
      for (var i = 0; i < 5; i++) {
        stream.add(
          sample(
            t: 1000 + i * 1000,
            processes: [process(1, 'a.exe', cpu: 5)],
            sensors: sensors,
          ),
        );
      }
      await tester.pumpAndSettle();
    }

    Finder inTile(String text) => find.descendant(
      of: find.byKey(const Key('stat-sensors')),
      matching: find.text(text),
    );

    testWidgets('a laptop: tile, charts and every sensor', (tester) async {
      final settings = AppSettings.inMemory();
      await pump(tester, laptopSensors(), settings: settings);
      expect(inTile('SENSORS'), findsOne);
      expect(inTile('61\u202f°C'), findsOne);

      await tester.tap(find.byKey(const Key('stat-sensors')));
      await tester.pumpAndSettle();
      expect(settings.overviewSection, OverviewSection.sensors);
      // The clock is the CPU's: its chart shows under the CPU's.
      for (final chart in ['temperature', 'fans', 'battery']) {
        expect(
          find.byKey(Key('chart-$chart'), skipOffstage: false),
          findsOne,
          reason: chart,
        );
      }
      final card = find.byKey(const Key('sensors'), skipOffstage: false);
      await tester.scrollUntilVisible(
        card,
        300,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      Finder inCard(String text) =>
          find.descendant(of: card, matching: find.textContaining(text));
      expect(inCard('Drive · Samsung SSD 980 PRO 1TB'), findsOne);
      expect(inCard('4.70 GHz (up to 4.90 GHz)'), findsOne);
      expect(inCard('2,450 RPM'), findsOne);
      expect(inCard('on battery · drawing 7.3 W · health 80%'), findsOne);
      expect(inCard('Not reported'), findsNothing, reason: 'all there');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the CPU clock: a number in the CPU section, its chart on '
        'a click', (tester) async {
      final settings = AppSettings.inMemory()
        ..overviewSection = OverviewSection.cpu;
      await pump(tester, laptopSensors(), settings: settings);
      final button = find.byKey(const Key('cpu-clock'));
      expect(button, findsOne);
      expect(
        find.descendant(of: button, matching: find.textContaining('GHz')),
        findsOne,
      );
      // Rarely needed: CPU usage keeps the height until it's asked for.
      expect(find.byKey(const Key('chart-clock')), findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('chart-clock'), skipOffstage: false),
        findsOne,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chart-clock')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a desktop says calmly what it doesn\'t report', (
      tester,
    ) async {
      final settings = AppSettings.inMemory()
        ..overviewSection = OverviewSection.sensors;
      await pump(
        tester,
        laptopSensors(fans: false, battery: false),
        settings: settings,
      );
      expect(find.byKey(const Key('chart-fans')), findsNothing);
      expect(find.byKey(const Key('chart-battery')), findsNothing);
      expect(
        find.textContaining(
          'Not reported by this computer: fans, battery.',
          skipOffstage: false,
        ),
        findsOne,
      );
      // One click to the page that says why.
      final link = find.byKey(
        const Key('sensors-capabilities'),
        skipOffstage: false,
      );
      expect(link, findsOne);
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      // The page checks in the background: no settling.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CapabilitiesPage), findsOne);
      Navigator.of(tester.element(find.byType(CapabilitiesPage))).pop();
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('a desktop without a battery doesn\'t miss one', (
      tester,
    ) async {
      final settings = AppSettings.inMemory()
        ..overviewSection = OverviewSection.sensors;
      await pump(
        tester,
        laptopSensors(fans: false, battery: false),
        settings: settings,
        hasBattery: false,
      );
      expect(
        find.textContaining(
          'Not reported by this computer: fans.',
          skipOffstage: false,
        ),
        findsOne,
      );
      expect(find.textContaining('battery', skipOffstage: false), findsNothing);
    });

    testWidgets('a machine without sensors has no tile', (tester) async {
      await pump(
        tester,
        const SensorsSample(temperatures: [], fans: [], batteries: []),
      );
      expect(find.byKey(const Key('stat-sensors')), findsNothing);
      expect(find.byKey(const Key('stat-cpu')), findsOne);
    });

    testWidgets('a section remembered from another computer explains itself', (
      tester,
    ) async {
      final settings = AppSettings.inMemory()
        ..overviewSection = OverviewSection.sensors;
      await pump(tester, null, settings: settings);
      expect(
        find.text(
          'This computer reports no temperatures, fans, clock or battery. '
          'That is common in virtual machines.',
          skipOffstage: false,
        ),
        findsOne,
      );
    });

    testWidgets('fits a phone-sized window in German', (tester) async {
      final settings = AppSettings.inMemory()
        ..overviewSection = OverviewSection.sensors;
      await pump(
        tester,
        laptopSensors(cpu: 97),
        locale: const Locale('de'),
        size: const Size(360, 800),
        settings: settings,
      );
      expect(tester.takeException(), isNull);
      expect(inTile('SENSOREN'), findsOne);
      expect(find.text('CPU-Takt', skipOffstage: false), findsWidgets);
      // Hot says so in words, not by colour alone.
      expect(find.textContaining('heiß', skipOffstage: false), findsWidgets);
    });
  });
}

/// The real storage source, but with a battery as the test says (`null`:
/// can't tell), so the tests don't depend on the machine running them.
class _Battery extends RustStorageSource {
  const _Battery(this.battery);

  final bool? battery;

  @override
  bool? hasBattery() => battery;
}
