import '../rust/api/mcp.dart' as rust;
import '../rust/api/mcp.dart' show McpSettingsInfo;

export '../rust/api/mcp.dart' show McpSettingsInfo;

/// The settings of the optional MCP server, which lets an AI assistant read
/// what the computer is doing. An interface so the UI can be tested without
/// touching the real settings file.
abstract interface class McpSource {
  McpSettingsInfo load();
  Future<void> save({required bool read, required List<String> disabled});
}

/// The real implementation, backed by the Rust core.
class RustMcpSource implements McpSource {
  const RustMcpSource();

  @override
  McpSettingsInfo load() => rust.mcpSettings();

  @override
  Future<void> save({required bool read, required List<String> disabled}) =>
      rust.setMcpSettings(read: read, disabled: disabled);
}
