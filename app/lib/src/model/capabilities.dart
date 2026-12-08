import '../rust/api/capabilities.dart' as rust;
import '../rust/api/capabilities.dart' show CapabilityReport;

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
}

/// The real check, backed by the Rust core.
class RustCapabilitySource implements CapabilitySource {
  const RustCapabilitySource();

  @override
  Future<CapabilityReport> read() => rust.readCapabilities();
}
