import 'package:a_better_taskmanager/src/ui/shown_listenable_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('holds still behind a dialog and on a hidden page, then '
      'catches up', (tester) async {
    final value = ValueNotifier(0);
    addTearDown(value.dispose);
    var builds = 0;
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [DialogObserver()],
        home: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (context, enabled, _) => TickerMode(
            enabled: enabled,
            child: ShownListenableBuilder(
              listenable: value,
              builder: (context) {
                builds++;
                return Text('value ${value.value}');
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('value 0'), findsOneWidget);
    value.value = 1;
    await tester.pump();
    expect(find.text('value 1'), findsOneWidget);

    // Behind a dialog: no rebuilds.
    showDialog<void>(
      context: tester.element(find.text('value 1')),
      builder: (_) => const Dialog(child: Text('dialog')),
    );
    await tester.pumpAndSettle();
    builds = 0;
    for (var i = 2; i < 6; i++) {
      value.value = i;
      await tester.pump();
    }
    expect(builds, 0);
    Navigator.pop(tester.element(find.text('dialog')));
    await tester.pumpAndSettle();
    expect(find.text('value 5'), findsOneWidget);

    // On a page that isn't shown: neither.
    shown.value = false;
    await tester.pump();
    builds = 0;
    value.value = 6;
    await tester.pump();
    expect(builds, 0);
    shown.value = true;
    await tester.pump();
    expect(find.text('value 6'), findsOneWidget);
    expect(openDialogs.value, 0);
  });
}
