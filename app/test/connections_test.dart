import 'package:a_better_taskmanager/src/model/connections.dart';
import 'package:a_better_taskmanager/src/rust/api/connections.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectionInfo conn(
  int? pid,
  String local,
  int localPort, {
  String? remote,
  int? remotePort,
  NetState state = NetState.established,
  NetProtocol protocol = NetProtocol.tcp,
}) => ConnectionInfo(
  protocol: protocol,
  localAddress: local,
  localPort: localPort,
  remoteAddress: remote,
  remotePort: remote == null ? null : remotePort,
  state: state,
  pid: pid,
);

void main() {
  final names = {1: 'browser', 2: 'agent'};
  final all = [
    conn(1, '10.0.0.2', 50000, remote: '93.184.216.34', remotePort: 443),
    conn(2, '0.0.0.0', 8080, state: NetState.listen),
    conn(null, '10.0.0.2', 40000, remote: '1.1.1.1', remotePort: 53),
    conn(2, '::1', 9000, remote: '::1', remotePort: 9001),
    conn(
      1,
      '10.0.0.2',
      50001,
      remote: '1.2.3.4',
      remotePort: 80,
      state: NetState.timeWait,
    ),
  ];

  test('orders addresses by value, IPv4 before IPv6', () {
    final sorted = ['::1', '10.0.0.10', 'x', '9.0.0.1', '10.0.0.9', 'fe80::1']
      ..sort(compareAddresses);
    expect(sorted, ['9.0.0.1', '10.0.0.9', '10.0.0.10', '::1', 'fe80::1', 'x']);
  });

  test('orders connections per column; listening ports have no remote', () {
    final order = ConnectionOrder(names);
    final byRemote = [...all]..sort(order.remote);
    expect(byRemote.first.remoteAddress, '1.1.1.1');
    expect(byRemote.last.state, NetState.listen);
    final byState = [...all]..sort(order.state);
    expect(byState.first.state, NetState.listen);
    expect(byState.last.state, NetState.timeWait);
  });

  test('formats IPv6 endpoints with brackets', () {
    expect(formatEndpoint('1.2.3.4', 80), '1.2.3.4:80');
    expect(formatEndpoint('2001:db8::1', 443), '[2001:db8::1]:443');
  });

  test('filters active, listening and all', () {
    expect(arrangeConnections(all, names: names).map((c) => c.localPort), [
      9000,
      50000,
      40000,
    ], reason: 'by process name, unknown owners last, no recently closed');
    expect(
      arrangeConnections(
        all,
        names: names,
        filter: ConnectionFilter.listening,
      ).single.localPort,
      8080,
    );
    expect(
      arrangeConnections(all, names: names, filter: ConnectionFilter.all),
      hasLength(5),
    );
  });

  test('tells local-only from network-reachable listening ports', () {
    Reach? reach(String address) =>
        reachOf(conn(1, address, 80, state: NetState.listen));
    expect(reach('127.0.0.1'), Reach.local);
    expect(reach('127.0.0.53'), Reach.local);
    expect(reach('::1'), Reach.local);
    expect(reach('0.0.0.0'), Reach.network);
    expect(reach('::'), Reach.network);
    expect(reach('192.168.1.20'), Reach.network);
    expect(reachOf(all.first), isNull, reason: 'not a listening port');
  });

  test('searches name, PID and endpoints; filters by process', () {
    List<int> ports(String q) => [
      for (final c in arrangeConnections(
        all,
        names: names,
        filter: ConnectionFilter.all,
        query: q,
      ))
        c.localPort,
    ];
    expect(ports('BROWSER'), [50001, 50000]);
    expect(ports('2'), containsAll([8080, 9000]), reason: 'PID 2');
    expect(ports(':443'), [50000]);
    expect(ports('[::1]'), [9000]);
    expect(
      arrangeConnections(all, names: names, pid: 2).single.localPort,
      9000,
    );
  });
}
