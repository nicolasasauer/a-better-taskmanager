import '../rust/api/connections.dart';

/// Where connection lists come from: the Rust core in the app, a fake in
/// tests.
abstract interface class ConnectionSource {
  Future<List<ConnectionInfo>> list();
}

class RustConnectionSource implements ConnectionSource {
  const RustConnectionSource();

  @override
  Future<List<ConnectionInfo>> list() => listConnections();
}

/// Which connections the view shows.
enum ConnectionFilter {
  /// Connections to another machine or program (including ones being set
  /// up or closed), without recently closed ones.
  active,

  /// Ports waiting for incoming connections.
  listening,

  all,
}

bool _matchesFilter(ConnectionInfo c, ConnectionFilter filter) =>
    switch (filter) {
      ConnectionFilter.all => true,
      ConnectionFilter.listening => c.state == NetState.listen,
      ConnectionFilter.active =>
        c.state != NetState.listen &&
            c.state != NetState.timeWait &&
            c.state != NetState.closed,
    };

/// Who can reach a listening port.
enum Reach {
  /// Bound to the loopback address: only programs on this computer.
  local,

  /// Bound to all addresses or a network address: other machines too
  /// (unless a firewall blocks them).
  network,
}

/// Who can reach [c], for listening ports; `null` for other connections.
Reach? reachOf(ConnectionInfo c) {
  if (c.state != NetState.listen) return null;
  final a = c.localAddress;
  return a.startsWith('127.') || a == '::1' ? Reach.local : Reach.network;
}

/// `1.2.3.4:443`, or `[2001:db8::1]:443` for IPv6.
String formatEndpoint(String address, int port) =>
    address.contains(':') ? '[$address]:$port' : '$address:$port';

/// The connections to show, in a stable order: by process name, then PID,
/// protocol and addresses, so rows keep their place between refreshes.
///
/// [query] matches the process name, the PID and both endpoints
/// (case-insensitive); [pid] restricts the list to one process.
List<ConnectionInfo> arrangeConnections(
  List<ConnectionInfo> all, {
  required Map<int, String> names,
  ConnectionFilter filter = ConnectionFilter.active,
  String query = '',
  int? pid,
}) {
  final q = query.trim().toLowerCase();
  String nameOf(ConnectionInfo c) =>
      c.pid == null ? '' : (names[c.pid] ?? '').toLowerCase();
  bool matches(ConnectionInfo c) {
    if (q.isEmpty) return true;
    final remote = c.remoteAddress == null
        ? ''
        : formatEndpoint(c.remoteAddress!, c.remotePort!);
    return nameOf(c).contains(q) ||
        '${c.pid}' == q ||
        formatEndpoint(c.localAddress, c.localPort).contains(q) ||
        remote.contains(q);
  }

  final shown = [
    for (final c in all)
      if (_matchesFilter(c, filter) &&
          (pid == null || c.pid == pid) &&
          matches(c))
        c,
  ];
  int compare(ConnectionInfo a, ConnectionInfo b) {
    // Unknown owners last.
    if ((a.pid == null) != (b.pid == null)) return a.pid == null ? 1 : -1;
    var c = nameOf(a).compareTo(nameOf(b));
    if (c != 0) return c;
    c = (a.pid ?? 0).compareTo(b.pid ?? 0);
    if (c != 0) return c;
    c = a.protocol.index.compareTo(b.protocol.index);
    if (c != 0) return c;
    c = (a.remoteAddress ?? '').compareTo(b.remoteAddress ?? '');
    if (c != 0) return c;
    c = (a.remotePort ?? 0).compareTo(b.remotePort ?? 0);
    if (c != 0) return c;
    c = a.localAddress.compareTo(b.localAddress);
    if (c != 0) return c;
    return a.localPort.compareTo(b.localPort);
  }

  return shown..sort(compare);
}
