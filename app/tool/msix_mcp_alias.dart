// Gives the MSIX the command `tm-mcp` for the MCP server (tm-mcp.exe), so
// an AI assistant can start it from anywhere. The alias belongs to the app
// itself but starts tm-mcp.exe (declared as Windows Terminal declares `wt`): the
// Store refuses a second, hidden ("headless") application. The msix package
// can only give the main program an alias, so the release workflow runs
// this between `msix:build` and `msix:pack`:
//
//   dart run tool/msix_mcp_alias.dart build/windows/x64/runner/Release/AppxManifest.xml
//
// tm-mcp.exe must already be in that folder. Started through the alias it
// runs with the app's package identity, so it sees the same settings and
// history as the app.

import 'dart:io';

/// The command assistants run.
const mcpAlias = 'tm-mcp.exe';

const _uap3 = 'http://schemas.microsoft.com/appx/manifest/uap/windows10/3';
const _desktop = 'http://schemas.microsoft.com/appx/manifest/desktop/windows10';
const _desktop4 =
    'http://schemas.microsoft.com/appx/manifest/desktop/windows10/4';

/// [manifest] with the MCP server's alias added; unchanged if it is
/// already there.
String addMcpAlias(String manifest) {
  if (manifest.contains('Executable="$mcpAlias"')) return manifest;
  final app = manifest.indexOf('<Application ');
  final appEnd = app < 0 ? -1 : manifest.indexOf('</Application>', app);
  if (appEnd < 0) {
    throw const FormatException('no <Application> in the manifest');
  }
  var out = manifest;
  // A console program: the assistant talks to it over stdin and stdout.
  const extension =
      '''
          <uap3:Extension Category="windows.appExecutionAlias" Executable="$mcpAlias" EntryPoint="Windows.FullTrustApplication">
            <uap3:AppExecutionAlias desktop4:Subsystem="console">
              <desktop:ExecutionAlias Alias="$mcpAlias"/>
            </uap3:AppExecutionAlias>
          </uap3:Extension>''';
  final extensions = out.indexOf('<Extensions>', app);
  if (extensions >= 0 && extensions < appEnd) {
    final at = extensions + '<Extensions>'.length;
    out = '${out.substring(0, at)}\n$extension${out.substring(at)}';
  } else {
    out =
        '${out.substring(0, appEnd)}  <Extensions>\n$extension\n'
        '        </Extensions>\n      ${out.substring(appEnd)}';
  }
  for (final (prefix, uri) in [
    ('uap3', _uap3),
    ('desktop', _desktop),
    ('desktop4', _desktop4),
  ]) {
    if (!out.contains('xmlns:$prefix=')) {
      out = out.replaceFirst('<Package ', '<Package xmlns:$prefix="$uri" ');
    }
  }
  return out;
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
  stdout.writeln('MCP server alias added to ${file.path}');
}
