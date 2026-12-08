import 'package:flutter_test/flutter_test.dart';

import '../tool/msix_mcp_alias.dart';

const _manifest = '''
<?xml version="1.0" encoding="utf-8"?>
  <Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
          xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
          xmlns:desktop4="http://schemas.microsoft.com/appx/manifest/desktop/windows10/4"
          IgnorableNamespaces="uap3 desktop">
    <Applications>
      <Application Id="ABetterTaskmanager" Executable="a_better_taskmanager.exe" EntryPoint="Windows.FullTrustApplication">
      </Application>
    </Applications>
  </Package>''';

void main() {
  test('adds the server as a hidden console program with an alias', () {
    final out = addMcpAlias(_manifest);
    expect(out, contains('xmlns:uap5="http://schemas.microsoft.com/'));
    expect(out, contains('Executable="tm-mcp.exe"'));
    expect(out, contains('AppListEntry="none"'));
    expect(out, contains('<uap5:ExecutionAlias Alias="tm-mcp.exe"/>'));
    expect(out, contains('desktop4:Subsystem="console"'));
    // The app stays first, both inside <Applications>.
    final app = out.indexOf('a_better_taskmanager.exe');
    final server = out.indexOf('Id="McpServer"');
    expect(app, lessThan(server));
    expect(server, lessThan(out.indexOf('</Applications>')));
    expect('</Applications>'.allMatches(out), hasLength(1));
  });

  test('running it twice changes nothing', () {
    final once = addMcpAlias(_manifest);
    expect(addMcpAlias(once), once);
  });

  test('refuses a file that is no app manifest', () {
    expect(() => addMcpAlias('<Package/>'), throwsFormatException);
  });
}
