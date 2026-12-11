// Renders the screenshots in docs/screenshots/ from a scripted demo, so they
// show what the app is for instead of random curves:
//
//   cd app && flutter test tool/readme_screenshots_test.dart --update-goldens
//
// Not part of `flutter test` (which only runs test/). The demo machine is in
// demo.dart.

import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:a_better_taskmanager/src/ui/process_details_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

/// Opens the details of a browser process from the process list.
Future<void> _openDetails(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
  await tester.pumpAndSettle();
  final row = find.byKey(const Key('row-p:5411'));
  await tester.tap(row);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byType(ProcessDetailsSheet), findsOne);
}

void main() {
  Future<void> shoot(
    WidgetTester tester, {
    required String file,
    required Brightness brightness,
    Size size = const Size(1440, 900),
    double pixelRatio = 1,
    String folder = 'docs/screenshots',
    Locale locale = const Locale('en'),
    ProcessView processView = ProcessView.list,
    Future<void> Function(WidgetTester tester)? then,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final stream = await pumpDemo(
        tester,
        brightness: brightness,
        size: size,
        pixelRatio: pixelRatio,
        locale: locale,
        processView: processView,
      );
      await then?.call(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../$folder/$file.png'),
      );
      await stream.close();
    } finally {
      // Reset inside the test: the binding checks it before tear-down.
      debugDefaultTargetPlatformOverride = null;
    }
  }

  testWidgets('overview, dark', (tester) async {
    await shoot(tester, file: 'overview-dark', brightness: Brightness.dark);
  });

  testWidgets('overview, light', (tester) async {
    await shoot(tester, file: 'overview-light', brightness: Brightness.light);
  });

  testWidgets('processes with details', (tester) async {
    await shoot(
      tester,
      file: 'process-details',
      brightness: Brightness.light,
      then: _openDetails,
    );
  });

  testWidgets('phone, German, dark', (tester) async {
    await shoot(
      tester,
      file: 'phone-de-dark',
      brightness: Brightness.dark,
      size: const Size(400, 860),
      locale: const Locale('de'),
    );
  });

  // Microsoft Store screenshots: 1920 × 1080 at 125 % scaling, as on a
  // typical laptop, in both languages.
  group('store', () {
    for (final (lang, locale) in [
      ('en', const Locale('en')),
      ('de', const Locale('de')),
    ]) {
      Future<void> store(
        WidgetTester tester,
        String name,
        Brightness brightness, {
        ProcessView processView = ProcessView.list,
        Future<void> Function(WidgetTester tester)? then,
      }) => shoot(
        tester,
        file: '$lang/$name',
        folder: 'store/screenshots',
        brightness: brightness,
        size: const Size(1920, 1080),
        pixelRatio: 1.25,
        locale: locale,
        processView: processView,
        then: then,
      );

      testWidgets('$lang the moment it got slow', (tester) async {
        await store(
          tester,
          '1-moment-dark',
          Brightness.dark,
          then: _selectBuild,
        );
      });
      testWidgets('$lang apps', (tester) async {
        await store(
          tester,
          '2-apps-light',
          Brightness.light,
          processView: ProcessView.apps,
          then: _openProcesses,
        );
      });
      testWidgets('$lang process details', (tester) async {
        await store(
          tester,
          '3-process-details',
          Brightness.dark,
          then: _openDetails,
        );
      });
      testWidgets('$lang overview, light', (tester) async {
        await store(tester, '4-overview-light', Brightness.light);
      });
    }
  });
}

/// Clicks the CPU chart in the middle of the build, so the busiest processes
/// of that moment show.
Future<void> _selectBuild(WidgetTester tester) async {
  final chart = tester.getRect(find.byKey(const Key('chart-cpu')));
  // The chart shows the last five minutes (180–480 s); the build peaks
  // around 270 s. Left of the plot are the axis labels.
  const plotLeft = 100.0, plotRight = 25.0;
  final x = chart.left + plotLeft + (chart.width - plotLeft - plotRight) * 0.3;
  await tester.tapAt(Offset(x, chart.center.dy));
  await tester.pumpAndSettle();
}

/// Opens the process list.
Future<void> _openProcesses(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
  await tester.pumpAndSettle();
}
