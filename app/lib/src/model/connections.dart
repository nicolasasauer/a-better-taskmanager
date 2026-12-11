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

/// Orders addresses by their value: IPv4 numerically, before IPv6;
/// anything unparsable after both, by its text.
int compareAddresses(String a, String b) {
  List<int>? bytes(String s) {
    try {
      return s.contains(':')
          ? Uri.parseIPv6Address(s)
          : Uri.parseIPv4Address(s);
    } on FormatException {
      return null;
    }
  }

  final x = bytes(a), y = bytes(b);
  if (x == null || y == null) {
    if (x != null) return -1;
    if (y != null) return 1;
    return a.compareTo(b);
  }
  if (x.length != y.length) return x.length.compareTo(y.length);
  for (var i = 0; i < x.length; i++) {
    final c = x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return 0;
}

/// How connections can be ordered: one per column of the list.
class ConnectionOrder {
  ConnectionOrder(Map<int, String> names)
    : _names = {
        for (final MapEntry(:key, :value) in names.entries)
          key: value.toLowerCase(),
      };

  final Map<int, String> _names;

  String _nameOf(ConnectionInfo c) =>
      c.pid == null ? '' : (_names[c.pid] ?? '');

  /// By process name; connections of unknown owners last.
  int name(ConnectionInfo a, ConnectionInfo b) {
    if ((a.pid == null) != (b.pid == null)) return a.pid == null ? 1 : -1;
    return _nameOf(a).compareTo(_nameOf(b));
  }

  int pid(ConnectionInfo a, ConnectionInfo b) =>
      (a.pid ?? -1).compareTo(b.pid ?? -1);

  int protocol(ConnectionInfo a, ConnectionInfo b) =>
      a.protocol.index.compareTo(b.protocol.index);

  int local(ConnectionInfo a, ConnectionInfo b) {
    final c = compareAddresses(a.localAddress, b.localAddress);
    return c != 0 ? c : a.localPort.compareTo(b.localPort);
  }

  /// By the remote end; listening ports (which have none) last.
  int remote(ConnectionInfo a, ConnectionInfo b) {
    final x = a.remoteAddress, y = b.remoteAddress;
    if ((x == null) != (y == null)) return x == null ? 1 : -1;
    if (x == null || y == null) return 0;
    final c = compareAddresses(x, y);
    return c != 0 ? c : (a.remotePort ?? 0).compareTo(b.remotePort ?? 0);
  }

  /// Along a connection's life: listening, connecting, connected, closing.
  int state(ConnectionInfo a, ConnectionInfo b) =>
      a.state.index.compareTo(b.state.index);

  /// The stable order rows keep between refreshes: by process name, then
  /// PID, protocol and addresses.
  int stable(ConnectionInfo a, ConnectionInfo b) {
    for (final compare in [name, pid, protocol, remote, local]) {
      final c = compare(a, b);
      if (c != 0) return c;
    }
    return 0;
  }
}

/// The connections that pass [filter], [query] and [pid], in their given
/// order.
///
/// [query] matches the process name, the PID and both endpoints
/// (case-insensitive); [pid] restricts the list to one process.
List<ConnectionInfo> filterConnections(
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

  return [
    for (final c in all)
      if (_matchesFilter(c, filter) &&
          (pid == null || c.pid == pid) &&
          matches(c))
        c,
  ];
}

/// The connections to show ([filterConnections]) in the stable order of
/// [ConnectionOrder.stable].
List<ConnectionInfo> arrangeConnections(
  List<ConnectionInfo> all, {
  required Map<int, String> names,
  ConnectionFilter filter = ConnectionFilter.active,
  String query = '',
  int? pid,
}) =>
    filterConnections(all, names: names, filter: filter, query: query, pid: pid)
      ..sort(ConnectionOrder(names).stable);
