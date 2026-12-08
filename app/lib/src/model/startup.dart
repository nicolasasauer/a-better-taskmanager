import '../rust/api/actions.dart' show ActionOutcome;
import '../rust/api/startup.dart' as rust;
import '../rust/api/startup.dart' show StartupEntry;

export '../rust/api/startup.dart'
    show StartupEntry, StartupScopeKind, StartupSourceKind;

/// The programs that start with the computer. An interface so the UI can
/// be tested without changing the real startup settings.
abstract interface class StartupSource {
  Future<List<StartupEntry>> list();
  Future<ActionOutcome> setEnabled(StartupEntry entry, bool enabled);
}

/// The real implementation, backed by the Rust core.
class RustStartupSource implements StartupSource {
  const RustStartupSource();

  @override
  Future<List<StartupEntry>> list() => rust.listStartupItems();

  @override
  Future<ActionOutcome> setEnabled(StartupEntry entry, bool enabled) =>
      rust.setStartupEnabled(id: entry.id, enabled: enabled);
}
