// Demo data for the pages beyond the overview and the process list – network,
// startup, services, storage, "what works on this computer", settings – so
// design_review_test.dart can render them. Built from the fakes of the
// widget tests; the processes match the demo machine in demo.dart.

import 'package:a_better_taskmanager/src/model/startup.dart';
import 'package:a_better_taskmanager/src/rust/api/connections.dart';
import 'package:a_better_taskmanager/src/rust/api/services.dart';

import '../test/capabilities_page_test.dart'
    show FakeCapabilities, standardUser;
import '../test/connections_page_test.dart' show FakeSource;
import '../test/connections_test.dart' show conn;
import '../test/fake_history.dart' show FakeHistory;
import '../test/services_view_test.dart' show FakeServices, service;
import '../test/startup_page_test.dart' show FakeStartup, entry;
import '../test/storage_page_test.dart' show FakeStorage;

export '../test/fake_history.dart' show FakeHistory;

/// The fakes for every page, filled with plausible data.
class DemoSources {
  final connections = FakeSource([
    conn(5400, '192.168.1.20', 51234, remote: '151.101.1.140', remotePort: 443),
    conn(
      5411,
      '192.168.1.20',
      51240,
      remote: '142.250.185.78',
      remotePort: 443,
    ),
    conn(6100, '192.168.1.20', 51302, remote: '140.82.112.25', remotePort: 443),
    conn(6300, '192.168.1.20', 51410, remote: '13.107.42.12', remotePort: 443),
    conn(812, '0.0.0.0', 135, state: NetState.listen),
    conn(4, '0.0.0.0', 445, state: NetState.listen),
    conn(7000, '127.0.0.1', 47321, state: NetState.listen),
    conn(
      null,
      '192.168.1.20',
      53211,
      remote: '192.168.1.1',
      remotePort: 53,
      protocol: NetProtocol.udp,
    ),
  ]);

  final startup = FakeStartup([
    entry(
      'onedrive',
      'Microsoft OneDrive',
      command:
          r'"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background',
      executable: r'C:\Program Files\Microsoft OneDrive\OneDrive.exe',
    ),
    entry(
      'afterlag',
      'Afterlag',
      command: r'"C:\Program Files\Afterlag\afterlag.exe" --minimized',
      executable: r'C:\Program Files\Afterlag\afterlag.exe',
    ),
    entry(
      'updater',
      'Vendor Updater',
      command: r'C:\Program Files\Vendor\update.exe /silent',
      scope: StartupScopeKind.allUsers,
      canChange: false,
    ),
    entry('chat', 'Chat', command: r'C:\Apps\chat.exe', enabled: false),
  ]);

  final services = FakeServices([
    service(
      'Spooler',
      'Print Spooler',
      pid: 812,
      description: 'Loads files to memory for later printing',
    ),
    service('WinDefend', 'Microsoft Defender Antivirus Service', pid: 2210),
    service(
      'wuauserv',
      'Windows Update',
      state: ServiceRunState.stopped,
      start: ServiceStartKind.manual,
    ),
  ]);

  final storage = FakeStorage();
  final capabilities = FakeCapabilities(standardUser());
  final history = FakeHistory();
}
