import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/profile.dart';
import 'package:leetcode_guard/guard/profile_cache.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'profile_shown.dart';

String? _text(String path) =>
    File(path).existsSync() ? File(path).readAsStringSync() : null;

void _set(String path, String? text) {
  if (File(path).existsSync()) File(path).deleteSync();
  if (text != null) put(path, text);
}

void main() {
  test('the mirror is read, damage and all, as Python reads it', () {
    catchLog();
    final path = tempHome().data('profile_cache.json');
    for (final row in golden('net2_profile_cache_read')) {
      final file = (row as Map<String, dynamic>)['file'] as String?;
      _set(path, file);
      expect(shown(readProfileCache(path)), row['profile'], reason: file);
    }
  });

  test('refreshing asks, writes and falls back as Python does', () async {
    final log = catchLog();
    final home = tempHome();
    final path = home.data('profile_cache.json');
    final progress = home.data('progress_cache.json');
    for (final row in golden('net2_profile_refresh')) {
      final expected = row as Map<String, dynamic>;
      final answer = expected['answer'] as Map<String, dynamic>;
      _set(path, expected['cache'] as String?);
      _set(progress, null);
      log.clear();
      final asked = <Object?>[];
      final found = await refreshProfile(
        home,
        now: (expected['now'] as num).toDouble(),
        creditCount: expected['credits'] as int,
        open: () => (
          post: (query, variables) async {
            expect(query, profileQuery);
            asked.add(variables);
            return Answer(
              data: answer['data'] as Map<String, dynamic>?,
              errors: (answer['errors'] as List? ?? const []).cast<String>(),
              transportError: answer['transport'] as String?,
            );
          },
          signIn: SignIn.load(home.config('cookies.json')),
          username: 'kuhy',
        ),
      );
      final reason = '$expected';
      expect(asked, expected['asked'], reason: reason);
      expect(shown(found), expected['profile'], reason: reason);
      expect(_text(path), expected['file'], reason: reason);
      expect(_text(progress), expected['progress'], reason: reason);
      // The sign-in of this stand-in says that there are no cookies.
      expect(
        log.where((line) => !line.contains('cookie')),
        expected['log'],
        reason: reason,
      );
    }
  });

  test('a fresh mirror needs no client', () async {
    final home = tempHome();
    const profile = Profile(
      solved: {'Easy': 1, 'Medium': 0, 'Hard': 0},
      total: {'Easy': 2, 'Medium': 2, 'Hard': 2},
      calendar: null,
      acceptanceRate: null,
      fetchedAt: 100,
    );
    expect(writeProfileCache(home.data('profile_cache.json'), profile), isTrue);
    final found = await refreshProfile(home, now: 101, creditCount: 0);
    expect(shown(found), shown(profile));
  });

  test('a mirror that cannot be written is reported', () {
    final log = catchLog();
    final home = tempHome();
    put(home.data('taken'), 'a file, not a folder');
    const profile = Profile(
      solved: {},
      total: {},
      calendar: null,
      acceptanceRate: null,
      fetchedAt: 0,
    );
    expect(
      writeProfileCache(home.data('taken/profile.json'), profile),
      isFalse,
    );
    expect(log.single, startsWith('could not write profile cache to '));
  });
}
