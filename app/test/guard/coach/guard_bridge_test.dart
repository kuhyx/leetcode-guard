import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leetcode_guard/guard/coach/guard_bridge.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

Asker Function(GuardFiles) _answering(Answer answer) => (files) {
  final real = openLeetCode(files);
  return (
    post: (query, variables) async => answer,
    signIn: real.signIn,
    username: 'kuhy',
  );
};

void main() {
  setUp(catchLog);

  test('solved problems are those LeetCode says are accepted', () async {
    const accepted = Answer(
      data: {
        'question': {'status': 'ac'},
      },
    );
    final open = _answering(accepted);
    expect(await solvedSlugs(tempHome(), ['a', 'b'], open: open), {'a', 'b'});
    final down = _answering(const Answer(transportError: 'down'));
    expect(await solvedSlugs(tempHome(), ['a'], open: down), <String>{});
  });

  test('no answer about the latest solves is not an empty list', () async {
    final down = _answering(const Answer(transportError: 'down'));
    final probe = await recentAccepted(tempHome(), open: down);
    expect(probe.usable, isFalse);
    expect(probe.reason, 'cannot reach LeetCode: down');
  });

  test('the phone token comes from the cached session', () async {
    final files = tempHome();
    put('${files.home}/.config/crdt-sync/firebase.json', {
      'apiKey': 'k',
      'databaseUrl': 'https://x.invalid',
      'projectId': 'p',
      'uid': 'u',
      'email': 'a@b.invalid',
    });
    put('${files.home}/.config/app/firebase_auth.json', {
      'id_token': 'the-token',
      'refresh_token': 'r',
      'expires_at': '2099-01-01T00:00:00+00:00',
    });
    final token = await phoneIdToken(
      files,
      'app',
      timeout: const Duration(seconds: 1),
      network: MockClient((_) async => http.Response('', 500)),
    );
    expect(await token(), 'the-token');
  });
}
