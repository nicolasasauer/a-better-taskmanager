import '../rust/api/agent.dart' as agent;
import '../rust/api/agent.dart' show AgentActionResult, AgentInfo;
import '../rust/api/capabilities.dart' as rust;
import '../rust/api/capabilities.dart' show CapabilityReport;

export '../rust/api/agent.dart'
    show AgentActionResult, AgentActionStatus, AgentInfo, AgentRunState;
export '../rust/api/capabilities.dart'
    show
        CapabilityEntry,
        CapabilityFeature,
        CapabilityReason,
        CapabilityReport,
        CapabilityStatus;

/// What works on this computer. An interface so the page can be tested
/// with any combination of rights.
abstract interface class CapabilitySource {
  Future<CapabilityReport> read();

  /// The background service: installed? running?
  AgentInfo agentInfo();

  /// Installs or removes the service; asks for elevated rights.
  Future<AgentActionResult> installAgent();
  Future<AgentActionResult> uninstallAgent();
}

/// The real check, backed by the Rust core.
class RustCapabilitySource implements CapabilitySource {
  const RustCapabilitySource();

  @override
  Future<CapabilityReport> read() => rust.readCapabilities();

  @override
  AgentInfo agentInfo() => agent.agentInfo();

  @override
  Future<AgentActionResult> installAgent() => agent.installAgent();

  @override
  Future<AgentActionResult> uninstallAgent() => agent.uninstallAgent();
}
