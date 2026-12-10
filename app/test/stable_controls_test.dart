// Regression tests for "nothing moves when clicked" (checklist L1/L2) on the
// main screens, in the app's real theme, in English and German, wide and
// narrow: every segmented toggle and every button whose label changes.

import 'dart:async';

import 'package:a_better_taskmanager/l10n/generated/app_localizations.dart';
import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/app_theme.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_history.dart';
import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;
import 'stable_controls.dart';

/// The overview's vertical scroll view.
final _page = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

void main() {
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

  Future<void> pumpShell(
    WidgetTester tester, {
    required Locale locale,
    required Size size,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: appTheme(brightness),
        home: HomeShell(
          controller: controller,
          settings: AppSettings.inMemory(),
          history: FakeHistory(),
          sampleInterval: const Duration(milliseconds: 100),
          onSampleIntervalChanged: (_) {},
          processActions: FakeActions(),
          themeMode: ThemeMode.system,
          onThemeModeChanged: (_) {},
        ),
      ),
    );
    for (var t = 0; t < 30; t++) {
      stream.add(
        sample(
          t: t * 1000,
          cpu: 20 + (t % 7) * 10,
          cores: [10, 90, 40, 60],
          processes: [
            process(1, 'browser', cpu: 30, memory: 900 << 20),
            process(2, 'editor', cpu: 5, memory: 400 << 20),
            process(3, 'build', cpu: 50, memory: 1 << 30, parent: 2),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
  }

  for (final locale in const [Locale('en'), Locale('de')]) {
    for (final (width, size) in const [
      ('wide', Size(1440, 900)),
      ('narrow', Size(400, 860)),
    ]) {
      final name = '${locale.languageCode}, $width';

      testWidgets('overview: CPU "total / per core" stays in place, $name', (
        tester,
      ) async {
        await pumpShell(tester, locale: locale, size: size);
        final toggle = find.byKey(const Key('cpu-per-core'));
        await tester.scrollUntilVisible(toggle, 200, scrollable: _page);
        await tester.pumpAndSettle();
        await expectStableSegments(
          tester,
          toggle,
          // The chart's title and the time span picker above it.
          neighbours: [
            find.text(
              locale.languageCode == 'de' ? 'CPU-Auslastung' : 'CPU usage',
            ),
          ],
        );
      });

      testWidgets('overview: "Pause / Back to live" stays in place, $name', (
        tester,
      ) async {
        await pumpShell(tester, locale: locale, size: size);
        final range = size.width < 640
            ? find.byKey(const Key('chart-range-menu'))
            : find.byKey(const Key('chart-range'));
        await expectStableButton(
          tester,
          find.byKey(const Key('pause-toggle')),
          neighbours: [range],
        );
      });

      if (size.width >= 640) {
        testWidgets('overview: time span picker stays in place, $name', (
          tester,
        ) async {
          await pumpShell(tester, locale: locale, size: size);
          await expectStableSegments(
            tester,
            find.byKey(const Key('chart-range')),
            neighbours: [find.byKey(const Key('pause-toggle'))],
          );
        });
      }

      testWidgets('overview: event filter stays in place, $name', (
        tester,
      ) async {
        await pumpShell(tester, locale: locale, size: size);
        final toggle = find.byKey(const Key('events-shown'));
        await tester.scrollUntilVisible(toggle, 200, scrollable: _page);
        await tester.pumpAndSettle();
        await expectStableSegments(tester, toggle);
      });

      testWidgets('processes: "list / tree / apps" stays in place, $name', (
        tester,
      ) async {
        await pumpShell(tester, locale: locale, size: size);
        await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
        await tester.pumpAndSettle();
        await expectStableSegments(
          tester,
          find.byKey(const Key('process-view')),
        );
      });

      testWidgets('settings: theme and line style stay in place, $name', (
        tester,
      ) async {
        await pumpShell(tester, locale: locale, size: size);
        final settings = find.byKey(const Key('settings'));
        if (settings.evaluate().isEmpty) {
          // Narrow: behind "More".
          await tester.tap(find.byKey(const Key('nav-more')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const Key('settings')).first);
        await tester.pumpAndSettle();
        await expectStableSegments(
          tester,
          find.byKey(const Key('theme-mode')),
          neighbours: [find.byKey(const Key('line-style'))],
        );
        await expectStableSegments(
          tester,
          find.byKey(const Key('line-style')),
          neighbours: [find.byKey(const Key('theme-mode'))],
        );
      });
    }
  }
}
