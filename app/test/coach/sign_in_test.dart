import 'dart:async';
import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/src/coach/device_id.dart';
import 'package:leetcode_guard/src/coach/rtdb_transport.dart';
import 'package:leetcode_guard/src/coach/sign_in.dart';
import 'package:leetcode_guard/src/data/external_launch.dart';

const _cookies = 'a=1; LEETCODE_SESSION=sess; csrftoken=tok';

final class _Device implements DeviceIdStore {
  @override
  Future<String> deviceId() async => 'phone-dev';
}

InMemoryCredentialStore _signedIn() {
  final store = InMemoryCredentialStore();
  unawaited(
    store.save(
      FirebaseCredentials(
        idToken: 'tok',
        refreshToken: 'r',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    ),
  );
  return store;
}

void main() {
  final now = DateTime(2026, 12, 29, 12);
  late List<String> calls;
  late String sent;

  SignInSender sender({
    String? cookies = _cookies,
    int? beatAgoMs = 0,
    Map<String, Object?>? result = const {'ok': true},
    int status = 200,
    Map<String, Object?>? first,
  }) {
    var early = first;
    calls = [];
    sent = '';
    return SignInSender(
      transport: RtdbCoachTransport(
        open: () async => FirebaseRestClient(
          databaseUrl: 'https://db.example',
          auth: FirebaseTokenProvider(apiKey: 'k', store: _signedIn()),
        ),
        databaseUrl: 'https://db.example/',
        httpClient: MockClient((request) async {
          final node = request.url.path.split('/').last;
          calls.add('${request.method} $node');
          if (request.method == 'PUT') sent = request.body;
          if (node == 'result.json' && early != null) {
            final stale = jsonEncode(early);
            early = null;
            return http.Response(jsonEncode(stale), status);
          }
          final body = switch (node) {
            'heartbeat.json' =>
              beatAgoMs == null
                  ? null
                  : {'beat': now.millisecondsSinceEpoch - beatAgoMs},
            'result.json' => result == null ? null : jsonEncode(result),
            _ => null,
          };
          return http.Response(jsonEncode(body), status);
        }),
      ),
      devices: _Device(),
      cookies: () async => cookies,
      pause: (_) async {},
      tries: 2,
      clock: () => now,
    );
  }

  test('sends the two cookies, then removes the request', () async {
    expect(await sender().send(), isNull);
    final body = (jsonDecode(sent) as Map)['body'];
    expect(body, {'session': 'sess', 'csrf': 'tok'});
    expect(calls.last, startsWith('DELETE '));
  });

  test('nothing is sent without a sign-in or a PC', () async {
    for (final header in [null, 'csrftoken=tok', 'LEETCODE_SESSION=; x']) {
      expect(await sender(cookies: header).send(), contains('Sign in'));
      expect(calls, isEmpty);
    }
    for (final ago in [null, 600000]) {
      expect(await sender(beatAgoMs: ago).send(), 'The PC is offline');
      expect(calls, ['GET heartbeat.json']);
    }
  });

  test('a refusal and a silent PC are said, and cleaned up', () async {
    final refused = sender(result: {'ok': false, 'error': 'expired'});
    expect(await refused.send(), 'expired');
    expect(calls.last, startsWith('DELETE '));
    expect(await sender(result: {'ok': false}).send(), contains('refused'));
    expect(await sender(result: null).send(), 'No reply from the PC');
    expect(calls.last, startsWith('DELETE '));
  });

  test('an old relay answering first does not hide the real one', () async {
    const old = {'ok': false, 'error': 'unknown request kind'};
    expect(await sender(first: old).send(), isNull);
    expect(await sender(result: old).send(), 'unknown request kind');
  });

  test('a database that does not answer is said', () async {
    expect(await sender(status: 500).send(), isNotNull);
  });

  test('the cookies come from the native view', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      kOpenChannel,
      (call) async => call.method == 'cookies' ? _cookies : null,
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        kOpenChannel,
        null,
      ),
    );
    expect(await webViewCookies(), _cookies);
  });
}
