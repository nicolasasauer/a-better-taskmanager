import '../rust/api/actions.dart' as actions;
import '../rust/api/autostart.dart' as rust;
import '../rust/api/autostart.dart' show AutostartStatus;

export '../rust/api/autostart.dart' show AutostartStatus;

/// Whether the app starts when the user signs in. An interface so the
/// settings can be tested without changing the real startup entries.
abstract interface class AutostartSource {
  Future<AutostartStatus> status();

  /// Switches it on or off; the state afterwards, which can differ from
  /// the one asked for (switched off in the system's settings, or set by
  /// policy). Throws with the system's message when that fails.
  Future<AutostartStatus> setEnabled(bool enabled);

  /// Opens the system's own list of startup apps; `false` if it can't.
  Future<bool> openSystemSettings();
}

/// The real implementation, backed by the Rust core.
class RustAutostartSource implements AutostartSource {
  const RustAutostartSource();

  @override
  Future<AutostartStatus> status() => rust.autostartStatus();

  @override
  Future<AutostartStatus> setEnabled(bool enabled) =>
      rust.setAutostart(enabled: enabled);

  @override
  Future<bool> openSystemSettings() async =>
      (await actions.openStartupSettings()).status == actions.ActionStatus.done;
}
