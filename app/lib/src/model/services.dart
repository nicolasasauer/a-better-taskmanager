import '../rust/api/actions.dart' show ActionOutcome;
import '../rust/api/services.dart' as rust;
import '../rust/api/services.dart'
    show ServiceCommand, ServiceEntry, ServiceList;

export '../rust/api/services.dart'
    show
        ServiceCommand,
        ServiceEntry,
        ServiceList,
        ServiceRunState,
        ServiceStartKind;

/// The background services. An interface so the UI can be tested without
/// touching real services.
abstract interface class ServiceSource {
  Future<ServiceList> list();
  Future<ActionOutcome> control(ServiceEntry service, ServiceCommand command);
}

/// The real implementation, backed by the Rust core.
class RustServiceSource implements ServiceSource {
  const RustServiceSource();

  @override
  Future<ServiceList> list() => rust.listServices();

  @override
  Future<ActionOutcome> control(ServiceEntry s, ServiceCommand command) =>
      rust.controlService(
        name: s.name,
        userService: s.userService,
        command: command,
      );
}
