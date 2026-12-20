// Renders the disk flow card before and after the memory manager and this
// app's own storage analysis got boxes of their own: a moment with memory
// paged out, and one with the analysis running where the per-process
// counters miss it. English light and German dark, wide and narrow.
//
//   cd app && flutter test tool/disk_flow_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/disk-flow/.

import 'dart:io';

import 'package:a_better_taskmanager/l10n/generated/app_localizations.dart';
import 'package:a_better_taskmanager/src/model/disk_flow.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/app_theme.dart';
import 'package:a_better_taskmanager/src/ui/disk_flow_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';
const _mb = 1 << 20;
const _kb = 1 << 10;

DriveSample _drive(int read, int write, double active) => DriveSample(
  name: '0 C:',
  activePercent: active,
  readBytesPerSec: read,
  writeBytesPerSec: write,
);

typedef _P = ({int pid, String name, int read, int write});

void main() {
  setUpAll(loadFonts);

  // Memory full: Windows writes it out to the page file.
  final paged = (
    drives: [_drive((1.6 * _mb).round(), (191.7 * _mb).round(), 94)],
    processes: <_P>[
      (pid: 10, name: 'cmd.exe', read: (1.6 * _mb).round(), write: 20 * _kb),
      (pid: 11, name: 'claude.exe', read: 0, write: 13 * _kb),
      (pid: 12, name: 'msedgewebview2.exe', read: 7 * _kb, write: 4 * _kb),
    ],
    pagingRead: 0.0,
    pagingWrite: 190.0 * _mb,
    ownScan: null as OwnScan?,
  );
  // This app analyses C: without administrator rights.
  final scanning = (
    drives: [_drive(48 * _mb, (2.4 * _mb).round(), 71)],
    processes: <_P>[
      (pid: 10, name: 'svchost.exe', read: 300 * _kb, write: 900 * _kb),
      (pid: 11, name: 'claude.exe', read: 20 * _kb, write: 600 * _kb),
      (pid: 12, name: 'msedgewebview2.exe', read: 7 * _kb, write: 400 * _kb),
    ],
    pagingRead: 1.0 * _mb,
    pagingWrite: 0.0,
    ownScan: (drive: '0 C:', measured: false) as OwnScan?,
  );

  for (final (lang, brightness) in [
    ('en', Brightness.light),
    ('de', Brightness.dark),
  ]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    for (final (width, wide) in [(1200.0, 'wide'), (420.0, 'narrow')]) {
      for (final (name, s) in [('paging', paged), ('scan', scanning)]) {
        testWidgets('$name-$lang-$theme-$wide', (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          tester.view.physicalSize = Size(width, wide == 'wide' ? 760 : 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          try {
            DiskFlow flow({required bool after}) => diskFlowOf(
              drives: s.drives,
              processes: s.processes,
              pagingRead: after ? s.pagingRead : 0,
              pagingWrite: after ? s.pagingWrite : 0,
              ownScan: after ? s.ownScan : null,
            );
            Widget labelled(String label, DiskFlow f) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 0, 4),
                  child: Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DiskFlowCard(flow: f, time: '23:42:01'),
              ],
            );
            final de = lang == 'de';
            await tester.pumpWidget(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: Locale(lang),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: appTheme(brightness),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        labelled(de ? 'Vorher' : 'Before', flow(after: false)),
                        labelled(de ? 'Nachher' : 'After', flow(after: true)),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(
              find.byType(MaterialApp),
              matchesGoldenFile(
                '../build/design-review/$_tag/disk-flow/'
                '$name-$lang-$theme-$wide.png',
              ),
            );
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }
}
