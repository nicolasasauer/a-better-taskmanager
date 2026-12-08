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
  test('gives the app an alias that starts the server, no second app', () {
    final out = addMcpAlias(_manifest);
    expect(
      out,
      contains('<uap3:Extension Category="windows.appExecutionAlias"'),
    );
    expect(out, contains('Executable="tm-mcp.exe"'));
    expect(out, contains('<desktop:ExecutionAlias Alias="tm-mcp.exe"/>'));
    // MakeAppx refuses a Subsystem on a uap3 alias.
    expect(out, isNot(contains('Subsystem')));
    // The Store refuses hidden ("headless") applications.
    expect(out, isNot(contains('AppListEntry="none"')));
    expect('<Application '.allMatches(out), hasLength(1));
    // Inside the app's own <Extensions>.
    final alias = out.indexOf('windows.appExecutionAlias');
    expect(out.indexOf('<Extensions>'), lessThan(alias));
    expect(alias, lessThan(out.indexOf('</Extensions>')));
    expect(
      out.indexOf('</Extensions>'),
      lessThan(out.indexOf('</Application>')),
    );
  });

  test('joins extensions the app already has', () {
    final withAlias = _manifest.replaceFirst(
      '</Application>',
      '<Extensions><uap3:Extension Category="windows.protocol"/></Extensions>\n      </Application>',
    );
    final out = addMcpAlias(withAlias);
    expect('<Extensions>'.allMatches(out), hasLength(1));
    expect(out, contains('windows.protocol'));
    expect(out, contains('<desktop:ExecutionAlias Alias="tm-mcp.exe"/>'));
  });

  test('running it twice changes nothing', () {
    final once = addMcpAlias(_manifest);
    expect(addMcpAlias(once), once);
  });

  test('refuses a file that is no app manifest', () {
    expect(() => addMcpAlias('<Package/>'), throwsFormatException);
  });
}
