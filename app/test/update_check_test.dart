import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/history.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/update_check.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_history.dart';
import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

class FakeReleases implements ReleaseSource {
  FakeReleases(this.release);
  Release? release;
  int asked = 0;

  @override
  Future<Release> latest() async {
    asked++;
    return release ?? (throw StateError('offline'));
  }
}

const _v14 = Release(
  tag: 'v1.4.0',
  url: 'https://github.com/owner/repo/releases/tag/v1.4.0',
  notes:
      "## What's Changed\n"
      '* Notice for new releases by @someone in https://github.com/o/r/pull/9\n'
      '* Faster charts\n\n'
      '**Full Changelog**: https://github.com/o/r/compare/v1.3.0...v1.4.0\n',
);

void main() {
  group('versions', () {
    test('compare number by number', () {
      expect(compareVersions('v1.4.0', '1.3.9'), 1);
      expect(compareVersions('1.10.0', '1.9.0'), 1);
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('v1.2.0', '1.2.1'), -1);
      expect(compareVersions('1.3.0+7', '1.3.0'), 0);
      expect(compareVersions('nightly', '1.0.0'), isNull);
    });

    test("GitHub's answer becomes a release; other links are refused", () {
      final r = parseGitHubRelease({
        'tag_name': 'v2.0.0',
        'html_url': 'https://github.com/o/r/releases/tag/v2.0.0',
        'body': 'notes',
      });
      expect(r.version, '2.0.0');
      expect(r.notes, 'notes');
      expect(
        () => parseGitHubRelease({
          'tag_name': 'v2.0.0',
          'html_url': 'https://example.com/download',
        }),
        throwsFormatException,
      );
      expect(Release.fromJson({'tag': 'v1', 'url': 'http://github.com'}), null);
    });

    test('the Store package is known by its folder', () {
      expect(
        isStoreInstall(
          windows: true,
          executable:
              r'C:\Program Files\WindowsApps\Pkg_1.0.0.0_x64__abc\app.exe',
        ),
        isTrue,
      );
      expect(
        isStoreInstall(windows: true, executable: r'C:\Tools\app\app.exe'),
        isFalse,
      );
      expect(
        isStoreInstall(windows: false, executable: '/opt/WindowsApps/app'),
        isFalse,
      );
    });

    test('release notes read as plain text', () {
      expect(
        plainReleaseNotes(_v14.notes),
        "What's Changed\n• Notice for new releases\n• Faster charts",
      );
    });
  });

  group('checker', () {
    late AppSettings settings;
    late FakeReleases source;
    var now = 0;

    UpdateChecker checker({bool supported = true}) => UpdateChecker(
      settings: settings,
      source: source,
      currentVersion: () async => '1.3.0',
      supported: supported,
      clockMs: () => now,
    );

    setUp(() {
      settings = AppSettings.inMemory();
      source = FakeReleases(_v14);
      now = 1000;
    });

    test('finds a newer release and asks at most once a day', () async {
      final c = checker();
      await c.checkIfDue();
      expect(c.available, _v14);
      expect(source.asked, 1);
      now += const Duration(hours: 23).inMilliseconds;
      await c.checkIfDue();
      expect(source.asked, 1);
      now += const Duration(hours: 2).inMilliseconds;
      await c.checkIfDue();
      expect(source.asked, 2);
    });

    test('remembers the release after a restart without asking', () async {
      await checker().checkIfDue();
      final again = checker();
      await again.checkIfDue();
      expect(source.asked, 1);
      expect(again.available, _v14);
    });

    test('nothing to show for the same or an older version', () async {
      source.release = const Release(
        tag: 'v1.3.0',
        url: 'https://github.com/o/r/releases/tag/v1.3.0',
      );
      final c = checker();
      await c.checkIfDue();
      expect(c.available, isNull);
    });

    test('a skipped version stays hidden, a later one shows', () async {
      final c = checker();
      await c.checkIfDue();
      c.skip(_v14);
      expect(c.available, isNull);
      source.release = const Release(
        tag: 'v1.5.0',
        url: 'https://github.com/o/r/releases/tag/v1.5.0',
      );
      now += const Duration(days: 1).inMilliseconds;
      await c.checkIfDue();
      expect(c.available?.tag, 'v1.5.0');
    });

    test('off: no question to GitHub and no notice', () async {
      settings.updateCheck = false;
      final c = checker();
      await c.checkIfDue();
      expect(source.asked, 0);
      expect(c.available, isNull);
      settings.updateCheck = true;
      await pumpEventQueue();
      expect(source.asked, 1);
      expect(c.available, _v14);
    });

    test('the Store package never asks', () async {
      final c = checker(supported: false);
      await c.checkIfDue();
      expect(source.asked, 0);
    });

    test('a failed check stays quiet and is tried again', () async {
      source.release = null;
      final c = checker();
      await c.checkIfDue();
      expect(c.available, isNull);
      source.release = _v14;
      await c.checkIfDue();
      expect(c.available, _v14);
    });
  });

  group('notice', () {
    late StreamController<SystemSample> stream;
    late MonitorController controller;
    late AppSettings settings;
    late FakeActions actions;
    late UpdateChecker updates;

    setUp(() {
      stream = StreamController<SystemSample>();
      controller = MonitorController(stream.stream);
      settings = AppSettings.inMemory();
      actions = FakeActions();
      updates = UpdateChecker(
        settings: settings,
        source: FakeReleases(_v14),
        currentVersion: () async => '1.3.0',
        clockMs: () => 0,
      );
    });
    tearDown(() async {
      updates.dispose();
      controller.dispose();
      await stream.close();
      TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
    });

    Future<void> show(
      WidgetTester tester, {
      Size size = const Size(1200, 800),
      Locale locale = const Locale('en'),
      HistoryService? history,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        localizedApp(
          HomeShell(
            controller: controller,
            settings: settings,
            history: history,
            sampleInterval: const Duration(seconds: 1),
            onSampleIntervalChanged: (_) {},
            processActions: actions,
            updateChecker: updates,
          ),
          locale: locale,
        ),
      );
      stream.add(sample(t: 1000));
      await tester.runAsync(updates.checkIfDue);
      await tester.pumpAndSettle();
    }

    testWidgets('names the new version and opens its page', (tester) async {
      await show(tester);
      expect(find.text('Update 1.4.0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-notice')));
      await tester.pumpAndSettle();
      expect(find.text('Version 1.4.0 is available'), findsOneWidget);
      expect(find.textContaining('You have version 1.3.0'), findsOneWidget);
      expect(find.textContaining('• Faster charts'), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-open')));
      await tester.pumpAndSettle();
      expect(actions.calls, ['open ${_v14.url}']);
      expect(find.byKey(const Key('update-dialog')), findsNothing);
      // "Open" doesn't put the notice away: it goes once the app is new.
      expect(find.byKey(const Key('update-notice')), findsOneWidget);
    });

    testWidgets('"Skip this version" puts the notice away', (tester) async {
      await show(tester);
      await tester.tap(find.byKey(const Key('update-notice')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('update-skip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-notice')), findsNothing);
      expect(settings.updateSkipped, 'v1.4.0');
    });

    testWidgets('an icon with a dot in narrow windows, in German', (
      tester,
    ) async {
      await show(
        tester,
        size: const Size(400, 800),
        locale: const Locale('de'),
      );
      expect(find.byKey(const Key('update-notice')), findsOneWidget);
      expect(find.byTooltip('Eine neue Version ist verfügbar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('update-notice')));
      await tester.pumpAndSettle();
      expect(find.text('Version 1.4.0 ist verfügbar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the setting turns the notice off', (tester) async {
      await show(tester, history: FakeHistory());
      await tester.tap(find.byKey(const Key('settings')));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('settings-update-check'));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(settings.updateCheck, isFalse);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-notice')), findsNothing);
    });
  });
}
