/// Why LeetCode cannot be reached (`_netcheck.py`).
///
/// An unplugged cable and a blocked name must not unlock like a real outage,
/// so there are three failure verdicts and only `remoteOutage` opens the gate.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';

/// Unrelated raw IPs that answer "is anything reachable?". No host names: a
/// DNS failure must not count as no connection.
const anchors = [('1.1.1.1', 443), ('8.8.8.8', 443), ('9.9.9.9', 443)];

/// The name whose addresses are judged.
const leetCodeHost = 'leetcode.com';

/// How long one anchor may take.
const anchorTimeout = Duration(seconds: 3);

/// Whether something answers at `host:port`.
typedef Connect = Future<bool> Function(String host, int port);

/// Every address of a name.
typedef Resolve = Future<List<String>> Function(String host);

/// Opens one TCP connection and closes it; throws [SocketException] if it
/// cannot.
typedef OpenTcp = Future<void> Function(
  String host,
  int port,
  Duration timeout,
);

/// Why LeetCode could not be reached.
enum NetworkVerdict {
  /// Reachable after all. Must not unlock: there is something to solve.
  online('online'),

  /// LeetCode itself is down.
  remoteOutage('remote-outage'),

  /// Nothing at all is reachable.
  localOffline('local-offline'),

  /// The name is answered or swallowed on this side.
  localTampered('local-tampered');

  new(this.word);

  /// The word Python stores.
  final String word;

  /// Whether this machine or its network is responsible.
  bool get isOurFault => this == localOffline || this == localTampered;
}

/// The verdict and the evidence behind it.
class NetworkDiagnosis {
  /// A verdict with its evidence.
  const new(this.verdict, this.reason, this.anchorsReachable, this.addresses);

  /// What happened.
  final NetworkVerdict verdict;

  /// The same, for the user.
  final String reason;

  /// How many of the [anchors] answered.
  final int anchorsReachable;

  /// What [leetCodeHost] resolved to.
  final List<String> addresses;

  /// Whether this alone opens the gate.
  bool get unlocks => verdict == NetworkVerdict.remoteOutage;
}

Future<void> _openSocket(String host, int port, Duration timeout) async {
  final socket = await Socket.connect(host, port, timeout: timeout);
  socket.destroy();
}

/// Whether a TCP connection to `host:port` completes.
Future<bool> tcpReachable(
  String host,
  int port, {
  Duration timeout = anchorTimeout,
  OpenTcp open = _openSocket,
}) async {
  try {
    await open(host, port, timeout);
    return true;
  } on SocketException catch (error) {
    guardLog('anchor $host:$port unreachable: $error');
    return false;
  }
}

/// Every address [host] resolves to, sorted, or nothing.
Future<List<String>> resolveHost(
  String host, {
  Future<List<InternetAddress>> Function(String) lookup =
      InternetAddress.lookup,
}) async {
  try {
    final found = await lookup(host);
    return {for (final one in found) one.address}.toList()..sort();
  } on SocketException catch (error) {
    guardLog('cannot resolve $host: $error');
    return const [];
  }
}

/// Decides which failure this is.
///
/// [identityOk] says whether a control fetch looks like LeetCode; it is only
/// asked when a remote verdict is otherwise on the table.
Future<NetworkDiagnosis> classifyNetwork({
  Connect connect = tcpReachable,
  Resolve resolve = resolveHost,
  Future<bool> Function()? identityOk,
}) async {
  var reachable = 0;
  for (final (host, port) in anchors) {
    if (await connect(host, port)) reachable++;
  }
  if (reachable == 0) {
    return NetworkDiagnosis(
      NetworkVerdict.localOffline,
      'This machine has no working internet connection -- none of '
      '${anchors.length} independent hosts responded.',
      0,
      const [],
    );
  }
  final addresses = await resolve(leetCodeHost);
  NetworkDiagnosis found(NetworkVerdict verdict, String reason) {
    if (verdict == NetworkVerdict.localTampered) {
      guardLog('leetcode-guard: $reason');
    }
    return NetworkDiagnosis(verdict, reason, reachable, addresses);
  }

  if (addresses.isEmpty) {
    return found(
      NetworkVerdict.localTampered,
      'The internet is reachable but $leetCodeHost does not resolve at '
      'all, which is what a local DNS block looks like.',
    );
  }
  if (isBlackholed(addresses)) {
    return found(
      NetworkVerdict.localTampered,
      '$leetCodeHost resolves to ${addresses.join(', ')}, which is not '
      'LeetCode -- the name is being answered locally.',
    );
  }
  if (identityOk != null && await identityOk()) {
    return found(
      NetworkVerdict.online,
      'LeetCode answered a direct probe -- the earlier failures were '
      'transient.',
    );
  }
  return found(
    NetworkVerdict.remoteOutage,
    'Your connection is fine and leetcode.com resolves normally, so '
    'LeetCode itself is unreachable. This is not something you can fix.',
  );
}

/// Whether any of [addresses] is a local redirect rather than the site:
/// loopback, unspecified or not globally reachable.
bool isBlackholed(List<String> addresses) {
  for (final text in addresses) {
    final bytes = _v4(text) ?? _v6(text);
    if (bytes == null) {
      guardLog("ignoring unparsable address '$text' for $leetCodeHost");
    } else if (_isPrivate(bytes)) {
      return true;
    }
  }
  return false;
}

/// Four plain decimal parts, no leading zeros, as Python insists.
List<int>? _v4(String text) {
  final parts = text.split('.');
  final plain = RegExp(r'^(0|[1-9][0-9]{0,2})$');
  if (parts.length != 4 || !parts.every(plain.hasMatch)) return null;
  final bytes = parts.map(int.parse).toList();
  return bytes.every((byte) => byte < 256) ? bytes : null;
}

/// The sixteen bytes; a `%zone` behind the address is allowed.
List<int>? _v6(String text) {
  final parts = text.split('%');
  if (parts.length > 2 || (parts.length == 2 && parts[1].isEmpty)) return null;
  final address = InternetAddress.tryParse(parts.first);
  if (address?.type != InternetAddressType.IPv6) return null;
  return address!.rawAddress;
}

// Python's `ipaddress` tables. Loopback and unspecified are inside them.
final List<(List<int>, int)> _private4 = _nets([
  '0.0.0.0/8', '10.0.0.0/8', '127.0.0.0/8', '169.254.0.0/16', //
  '172.16.0.0/12', '192.0.0.0/24', '192.0.0.170/31', '192.0.2.0/24',
  '192.168.0.0/16', '198.18.0.0/15', '198.51.100.0/24', '203.0.113.0/24',
  '240.0.0.0/4', '255.255.255.255/32',
]);
final List<(List<int>, int)> _public4 = _nets([
  '192.0.0.9/32',
  '192.0.0.10/32',
]);
final List<(List<int>, int)> _private6 = _nets([
  '::1/128', '::/128', '::ffff:0.0.0.0/96', '64:ff9b:1::/48', //
  '100::/64', '2001::/23', '2001:db8::/32', '2002::/16', '3fff::/20',
  'fc00::/7', 'fe80::/10',
]);
final List<(List<int>, int)> _public6 = _nets([
  '2001:1::1/128', '2001:1::2/128', '2001:3::/32', '2001:4:112::/48', //
  '2001:20::/28', '2001:30::/28',
]);

List<(List<int>, int)> _nets(List<String> texts) => [
  for (final [address, bits] in texts.map((text) => text.split('/')))
    (InternetAddress(address).rawAddress, int.parse(bits)),
];

bool _within(List<int> bytes, List<(List<int>, int)> nets) => nets.any((net) {
  final (base, bits) = net;
  for (var bit = 0; bit < bits; bit++) {
    final mask = 0x80 >> (bit % 8);
    if (bytes[bit ~/ 8] & mask != base[bit ~/ 8] & mask) return false;
  }
  return true;
});

bool _isPrivate(List<int> bytes) {
  if (bytes.length == 4) {
    return _within(bytes, _private4) && !_within(bytes, _public4);
  }
  // An IPv4 address written as IPv6 counts as the IPv4 one.
  final mapped =
      bytes.take(10).every((byte) => byte == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff;
  if (mapped) return _isPrivate(bytes.sublist(12));
  return _within(bytes, _private6) && !_within(bytes, _public6);
}
