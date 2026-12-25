import 'dart:io';

import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('every address is judged as Python judges it', () {
    final log = catchLog();
    for (final row in golden('net_addresses')) {
      final {'address': String address, 'blackholed': bool blackholed} =
          row as Map<String, dynamic>;
      log.clear();
      expect(isBlackholed([address]), blackholed, reason: address);
      expect(log, row['log'], reason: address);
    }
  });

  test('every verdict, reason and question matches Python', () async {
    final log = catchLog();
    for (final row in golden('net_verdicts')) {
      final expected = row as Map<String, dynamic>;
      final anchorsUp = (expected['anchors'] as List).cast<bool>();
      final identity = expected['identity'] as bool?;
      final asked = <String>[];
      var probes = 0;
      log.clear();
      final found = await classifyNetwork(
        connect: (host, port) async {
          asked.add('$host:$port');
          return anchorsUp[probes++];
        },
        resolve: (host) async {
          asked.add('resolve $host');
          return (expected['resolves'] as List).cast<String>();
        },
        identityOk: identity == null
            ? null
            : () async {
                asked.add('identity');
                return identity;
              },
      );
      expect(
        {
          'verdict': found.verdict.word,
          'reason': found.reason,
          'reachable': found.anchorsReachable,
          'addresses': found.addresses,
          'unlocks': found.unlocks,
          'ourFault': found.verdict.isOurFault,
          'asked': asked,
          'log': log,
        },
        {
          for (final key in [
            'verdict',
            'reason',
            'reachable',
            'addresses',
            'unlocks',
            'ourFault',
            'asked',
            'log',
          ])
            key: expected[key],
        },
      );
    }
  });

  test('a connection that opens is reachable, a refused one is not', () async {
    final log = catchLog();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    expect(await tcpReachable('127.0.0.1', port), isTrue);
    // Closing the server would free its port for a test that runs beside this.
    expect(await tcpReachable('127.0.0.2', port), isFalse);
    expect(log.single, startsWith('anchor 127.0.0.2:$port unreachable: '));
    await server.close();
  });

  test('the attempt gets the host, port and time limit', () async {
    final asked = <Object>[];
    await tcpReachable(
      '1.1.1.1',
      443,
      open: (host, port, timeout) async => asked.addAll([host, port, timeout]),
    );
    expect(asked, ['1.1.1.1', 443, anchorTimeout]);
  });

  test('addresses come back once each and sorted', () async {
    final found = await resolveHost(
      'leetcode.com',
      lookup: (_) async => [
        for (final text in ['9.9.9.9', '::1', '10.0.0.1', '9.9.9.9'])
          InternetAddress(text),
      ],
    );
    expect(found, ['10.0.0.1', '9.9.9.9', '::1']);
  });

  test('a failed lookup gives nothing', () async {
    final log = catchLog();
    final found = await resolveHost(
      'leetcode.com',
      lookup: (_) async => throw const SocketException('no such host'),
    );
    expect(found, isEmpty);
    expect(log.single, startsWith('cannot resolve leetcode.com: '));
  });
}
