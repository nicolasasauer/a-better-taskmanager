import 'dart:async';

import 'package:a_better_taskmanager/main.dart';
import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/theme_reveal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  late StreamController<SystemSample> stream;

  setUp(() => stream = StreamController<SystemSample>());
  tearDown(() => stream.close());

  Future<AppSettings> pumpApp(
    WidgetTester tester, {
    AppSettings? settings,
    Duration interval = const Duration(seconds: 1),
    List<Duration>? applied,
  }) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final s = settings ?? AppSettings.inMemory();
    await tester.pumpWidget(
      TaskManagerApp(
        samples: stream.stream,
        settings: s,
        initialSampleInterval: interval,
        setSampleInterval: (d) {
          applied?.add(d);
          return d;
        },
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    return s;
  }

  Brightness brightness(WidgetTester tester) =>
      Theme.of(tester.element(find.byKey(const Key('theme-toggle'))))
          .brightness;

  testWidgets('switches to dark and back, revealed from the toggle', (
    tester,
  ) async {
    final settings = await pumpApp(tester);
    expect(brightness(tester), Brightness.light);
    expect(find.byTooltip('Switch to dark mode'), findsOne);
    expect(find.byIcon(Icons.dark_mode_outlined), findsOne);

    await tester.tap(find.byKey(const Key('theme-toggle')));
    await tester.pump();
    // The old look is still over part of the window while the circle grows.
    expect(find.byKey(const Key('theme-reveal')), findsOne);
    expect(brightness(tester), Brightness.dark);
    await tester.pump(themeRevealDuration ~/ 2);
    expect(find.byKey(const Key('theme-reveal')), findsOne);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-reveal')), findsNothing);
    expect(find.byIcon(Icons.light_mode_outlined), findsOne);
    expect(settings.themeMode, ThemeMode.dark);

    await tester.tap(find.byKey(const Key('theme-toggle')));
    await tester.pumpAndSettle();
    expect(brightness(tester), Brightness.light);
    expect(settings.themeMode, ThemeMode.light);
  });

  testWidgets('remembers the choice; immediate without animations', (
    tester,
  ) async {
    final settings = AppSettings.inMemory()..themeMode = ThemeMode.dark;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester, settings: settings);
    expect(brightness(tester), Brightness.dark);

    await tester.tap(find.byKey(const Key('theme-toggle')));
    await tester.pump();
    expect(find.byKey(const Key('theme-reveal')), findsNothing);
    expect(brightness(tester), Brightness.light);
  });

  testWidgets('samples less often while minimised, as before when shown', (
    tester,
  ) async {
    final applied = <Duration>[];
    await pumpApp(
      tester,
      interval: const Duration(milliseconds: 100),
      applied: applied,
    );
    void lifecycle(List<AppLifecycleState> states) {
      for (final s in states) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    lifecycle([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    expect(applied, [backgroundSampleInterval]);
    lifecycle([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(applied, [
      backgroundSampleInterval,
      const Duration(milliseconds: 100),
    ]);
  });

  testWidgets('a slow interval stays as it is when minimised', (tester) async {
    final applied = <Duration>[];
    await pumpApp(
      tester,
      interval: const Duration(seconds: 2),
      applied: applied,
    );
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(applied, isEmpty);
  });
}
