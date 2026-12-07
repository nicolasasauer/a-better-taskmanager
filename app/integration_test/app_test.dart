import 'package:a_better_taskmanager/main.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => RustLib.init());

  testWidgets('shows live CPU usage collected by Rust', (tester) async {
    await tester.pumpWidget(
      TaskManagerApp(samples: watchSystem(intervalMs: 250)),
    );
    // Wait for the first samples to arrive from the Rust collector.
    for (
      var i = 0;
      i < 40 && find.byKey(const Key('stat-cpu')).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byKey(const Key('stat-cpu')), findsOneWidget);
    expect(find.text('CPU-Auslastung'), findsOneWidget);
  });
}
