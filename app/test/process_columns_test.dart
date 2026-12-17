import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/process_columns.dart';
import 'package:flutter_test/flutter_test.dart';

const c = ProcessColumn.values;

void main() {
  test('defaults show what the list always showed, and the network', () {
    expect(ColumnLayout.defaults.visible, [
      ProcessColumn.pid,
      ProcessColumn.cpu,
      ProcessColumn.memory,
      ProcessColumn.disk,
      ProcessColumn.network,
      ProcessColumn.swap,
      ProcessColumn.gpu,
    ]);
    expect(ColumnLayout.defaults.order.toSet(), ProcessColumn.values.toSet());
    expect(ColumnLayout.defaults.isDefault, isTrue);
  });

  test('round-trips through its stored form', () {
    final layout = ColumnLayout.defaults
        .withVisible(ProcessColumn.pid, false)
        .withVisible(ProcessColumn.started, true)
        .moved(ProcessColumn.started, -100);
    final stored = layout.encode();
    expect(stored, startsWith('started,-pid,cpu,'));
    expect(ColumnLayout.parse(stored), layout);
    expect(layout.isDefault, isFalse);
  });

  test('garbage and unknown names fall back sensibly', () {
    expect(ColumnLayout.parse(null), ColumnLayout.defaults);
    expect(ColumnLayout.parse(''), ColumnLayout.defaults);
    expect(ColumnLayout.parse('nonsense,,-'), ColumnLayout.defaults);
    // A layout from an older version without the newer columns: they
    // join after the column they follow by default, hidden as by default.
    final old = ColumnLayout.parse('memory,cpu,-pid,disk,future,cpu');
    expect(old.order.take(4), [
      ProcessColumn.memory,
      ProcessColumn.cpu,
      ProcessColumn.pid,
      ProcessColumn.disk,
    ]);
    expect(old.order.toSet(), ProcessColumn.values.toSet());
    expect(old.isVisible(ProcessColumn.pid), isFalse);
    expect(old.isVisible(ProcessColumn.swap), isTrue);
    expect(old.isVisible(ProcessColumn.started), isFalse);
    // The network column (newer) right after the disk, shown; its
    // directions after the disk's, hidden.
    expect(old.order.indexOf(ProcessColumn.network), 4);
    expect(old.isVisible(ProcessColumn.network), isTrue);
    expect(old.isVisible(ProcessColumn.netReceived), isFalse);
    expect(old.order.indexOf(ProcessColumn.swap), 5);
  });

  test('moves stay within the list', () {
    final l = ColumnLayout.defaults;
    expect(l.moved(ProcessColumn.pid, -1), same(l));
    expect(l.moved(ProcessColumn.pid, 1).order.take(2), [
      ProcessColumn.cpu,
      ProcessColumn.pid,
    ]);
    expect(l.moved(ProcessColumn.pid, 99).order.last, ProcessColumn.pid);
  });

  test('fitting keeps CPU and memory, then follows the order', () {
    final l = ColumnLayout.defaults;
    // Room for nothing: the essentials stay anyway.
    expect(l.fitting(0), [ProcessColumn.cpu, ProcessColumn.memory]);
    // Room for the essentials and the PID; disk doesn't fit and nothing
    // after it is shown, so the order of priority is the user's.
    expect(l.fitting(96 + 120 + 72 + 50), [
      ProcessColumn.pid,
      ProcessColumn.cpu,
      ProcessColumn.memory,
    ]);
    expect(
      l.fitting(10000, unavailable: {ProcessColumn.gpu, ProcessColumn.network}),
      [
        ProcessColumn.pid,
        ProcessColumn.cpu,
        ProcessColumn.memory,
        ProcessColumn.disk,
        ProcessColumn.swap,
      ],
    );
    // Switched-off essentials stay off.
    expect(l.withVisible(ProcessColumn.cpu, false).fitting(0), [
      ProcessColumn.memory,
    ]);
  });

  test('is remembered in the settings', () {
    final store = MemorySettingsStore();
    final settings = AppSettings(store);
    expect(settings.processColumns, ColumnLayout.defaults);
    settings.processColumns = ColumnLayout.defaults.withVisible(
      ProcessColumn.started,
      true,
    );
    expect(
      AppSettings(store).processColumns.isVisible(ProcessColumn.started),
      isTrue,
    );
    expect(c, isNotEmpty);
  });
}
