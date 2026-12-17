import 'dart:io';

import 'package:a_better_taskmanager/src/model/own_data.dart';
import 'package:a_better_taskmanager/src/ui/own_data_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_history.dart';
import 'helpers.dart';

void main() {
  test('adds up the data folder by kind', () async {
    final dir = await Directory.systemTemp.createTemp('glasstask-data-');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/history.sqlite3').writeAsBytesSync(List.filled(3000, 0));
    File('${dir.path}/history.sqlite3-wal')
        .writeAsBytesSync(List.filled(500, 0));
    File('${dir.path}/storage.sqlite3').writeAsBytesSync(List.filled(200, 0));
    File('${dir.path}/shared_preferences.json').writeAsStringSync('{}');

    final sizes = await ownDataSizes(dir.path);
    expect(sizes.history, 3500);
    expect(sizes.storageHistory, 200);
    expect(sizes.other, 2);
    expect(sizes.total, 3702);
    expect((await ownDataSizes('${dir.path}/missing')).total, 0);
  });

  testWidgets('shows the sizes and deletes the history after asking', (
    tester,
  ) async {
    final history = FakeHistory()..directory = '/data/glasstask';
    var sizes = const OwnDataSizes(
      history: 40 << 20,
      storageHistory: 2 << 20,
      other: 4096,
    );
    final revealed = <String>[];
    var cleared = 0;
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: OwnDataCard(
            history: history,
            onReveal: revealed.add,
            onCleared: () => cleared++,
            sizesOf: (_) async => sizes,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Glasstask's own data"), findsOne);
    expect(find.text('42.0 MB'), findsOne);
    expect(find.text('40.0 MB'), findsOne);

    await tester.tap(find.byKey(const Key('own-data-open')));
    expect(revealed, ['/data/glasstask']);

    // Asks first; cancelling keeps everything.
    await tester.tap(find.byKey(const Key('own-data-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(history.clears, 0);

    sizes = const OwnDataSizes(history: 0, storageHistory: 0, other: 4096);
    await tester.tap(find.byKey(const Key('own-data-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('own-data-clear-confirm')));
    await tester.pumpAndSettle();
    expect(history.clears, 1);
    expect(cleared, 1);
    expect(find.text('History deleted.'), findsOne);
    expect(find.text('4.0 KB'), findsWidgets);
  });
}
