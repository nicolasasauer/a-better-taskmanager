// Adds the MCP server (tm-mcp.exe) to the MSIX as a second, hidden
// application with the command `tm-mcp`, so an AI assistant can start it
// from anywhere. The msix package can only give the main program an alias,
// so the release workflow runs this between `msix:build` and `msix:pack`:
//
//   dart run tool/msix_mcp_alias.dart build/windows/x64/runner/Release/AppxManifest.xml
//
// tm-mcp.exe must already be in that folder. Started through the alias it
// runs with the app's package identity, so it sees the same settings and
// history as the app.

import 'dart:io';

/// The command assistants run.
const mcpAlias = 'tm-mcp.exe';

const _uap5 = 'http://schemas.microsoft.com/appx/manifest/uap/windows10/5';

/// [manifest] with the MCP server added; unchanged if it is already there.
String addMcpAlias(String manifest) {
  if (manifest.contains('Executable="$mcpAlias"')) return manifest;
  if (!manifest.contains('</Applications>')) {
    throw const FormatException('no <Applications> in the manifest');
  }
  var out = manifest;
  if (!out.contains('xmlns:uap5=')) {
    out = out.replaceFirst('<Package ', '<Package xmlns:uap5="$_uap5" ');
  }
  // A console program: the assistant talks to it over stdin and stdout.
  const app =
      '''
      <Application Id="McpServer" Executable="$mcpAlias" EntryPoint="Windows.FullTrustApplication"
        desktop4:Subsystem="console" desktop4:SupportsMultipleInstances="true">
        <uap:VisualElements AppListEntry="none" BackgroundColor="transparent"
          DisplayName="A Better Taskmanager MCP server"
          Description="Lets an AI assistant read what the computer is doing, when allowed in the app."
          Square150x150Logo="Images\\Square150x150Logo.png" Square44x44Logo="Images\\Square44x44Logo.png"/>
        <Extensions>
          <uap5:Extension Category="windows.appExecutionAlias" Executable="$mcpAlias" EntryPoint="Windows.FullTrustApplication">
            <uap5:AppExecutionAlias desktop4:Subsystem="console">
              <uap5:ExecutionAlias Alias="$mcpAlias"/>
            </uap5:AppExecutionAlias>
          </uap5:Extension>
        </Extensions>
      </Application>
    </Applications>''';
  return out.replaceFirst(RegExp(r'\s*</Applications>'), '\n$app');
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln(
      'usage: dart run tool/msix_mcp_alias.dart <AppxManifest.xml>',
    );
    exit(64);
  }
  final file = File(args.single);
  final folder = file.parent;
  if (!File('${folder.path}${Platform.pathSeparator}$mcpAlias').existsSync()) {
    stderr.writeln('$mcpAlias is missing in ${folder.path}');
    exit(1);
  }
  file.writeAsStringSync(addMcpAlias(file.readAsStringSync()));
  stdout.writeln('MCP server added to ${file.path}');
}
