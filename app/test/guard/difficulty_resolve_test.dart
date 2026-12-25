import 'dart:io';

import 'package:leetcode_guard/guard/difficulty_resolve.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

String? _text(String path) =>
    File(path).existsSync() ? File(path).readAsStringSync() : null;

void _set(String path, Object? text) {
  if (File(path).existsSync()) File(path).deleteSync();
  if (text != null) put(path, text);
}

// The time of writing is in the local zone, and the signature covers it.
String? _timeless(String? ledger) =>
    ledger?.replaceAll(RegExp('"(created_at|hmac)": "[^"]*"'), '"varies"');

Answer _answer(Object? reply) {
  if (reply is! Map<String, dynamic>) {
    return const Answer(data: {'question': null});
  }
  return Answer(
    data: reply['data'] as Map<String, dynamic>?,
    errors: (reply['errors'] as List? ?? const []).cast<String>(),
    transportError: reply['transport'] as String?,
  );
}

void main() {
  test('the marks are read and written as Python does', () {
    catchLog();
    final home = tempHome();
    final path = home.data('marks.json');
    final again = home.data('new/marks.json');
    for (final row in golden('net2_difficulty_marks')) {
      final expected = row as Map<String, dynamic>;
      _set(path, expected['file']);
      expect(saveUnresolved(again, loadUnresolved(path)), isTrue);
      expect(_text(again), expected['saved'], reason: '${expected['file']}');
    }
  });

  test('a problem is left alone for a day, as in Python', () {
    for (final row in golden('net2_difficulty_backoff')) {
      final [age, backedOff] = row as List<dynamic>;
      final marks = <String, double>{'a': 1000000.0 - (age as num)};
      expect(isBackedOff(marks, 'a', now: 1000000), backedOff, reason: '$age');
      expect(isBackedOff(marks, 'b', now: 1000000), isFalse);
    }
  });

  test('rows are resolved and written as Python does', () async {
    catchLog();
    final python =
        golden('net2_difficulty_resolve').single as Map<String, dynamic>;
    expect(difficultyQuery, python['query']);
    for (final row in python['cases'] as List<dynamic>) {
      final expected = row as Map<String, dynamic>;
      final home = tempHome();
      final marks = home.data('difficulty_unresolved.json');
      _set(home.difficulty, expected['ledger']);
      _set(home.pool, expected['pool']);
      _set(marks, expected['marks']);
      final answers = expected['answers'] as Map<String, dynamic>;
      final asked = <Object?>[];
      final found = await resolveDifficulties(
        home,
        (expected['slugs'] as List).cast<String>(),
        post: (query, variables) async {
          asked.add(variables['titleSlug']);
          return _answer(answers[variables['titleSlug']]);
        },
        now: goldenNow,
        key: goldenKey,
        maxFetch: expected['maxFetch'] as int,
      );
      final reason = '${expected['slugs']} ${expected['maxFetch']}';
      expect(asked, expected['asked'], reason: reason);
      expect(
        {
          'resolved': found.resolved,
          'fetched': found.fetched,
          'already': found.already,
          'failed': found.failed,
          'deferred': found.deferred,
          'backed_off': found.backedOff,
        },
        expected['result'],
        reason: reason,
      );
      expect(
        _timeless(_text(home.difficulty)),
        _timeless(expected['ledgerAfter'] as String?),
        reason: reason,
      );
      expect(_text(marks), expected['marksAfter'], reason: reason);
      if (expected['ledger'] == null || asked.contains('hard')) {
        final forged = Ledger.load(home.difficulty, goldenKey).tampered;
        expect(forged, 0, reason: reason);
      }
    }
  });

  test('a ledger that cannot be written counts its rows as failed', () async {
    final log = catchLog();
    final home = tempHome();
    Directory(home.difficulty).createSync(recursive: true);
    final found = await resolveDifficulties(
      home,
      ['a'],
      post: (query, variables) async => const Answer(
        data: {
          'question': {'difficulty': 'Easy'},
        },
      ),
      now: goldenNow,
      key: goldenKey,
    );
    expect(found.resolved, 0);
    expect(found.failed, 1);
    expect(log.last, startsWith('could not write the ledger to '));
  });

  test('marks that cannot be written are reported', () {
    final log = catchLog();
    final home = tempHome();
    put(home.data('taken'), 'a file, not a folder');
    expect(saveUnresolved(home.data('taken/marks.json'), {}), isFalse);
    expect(log.single, startsWith('could not write the unresolved'));
  });

  test('a probe is priced, and an unusable one asks nothing', () async {
    final home = tempHome();
    var asked = 0;
    Future<Answer> post(String query, Map<String, Object?> variables) async {
      asked++;
      return const Answer(
        data: {
          'question': {'difficulty': 'Hard'},
        },
      );
    }

    final unknown = await resolveProbe(
      home,
      const SolveProbe.unknown('offline'),
      post: post,
      now: goldenNow,
      key: goldenKey,
    );
    expect(unknown.resolved, 0);
    expect(asked, 0);
    final known = await resolveProbe(
      home,
      const SolveProbe.known([
        AcSubmission(
          id: '1',
          title: 'A',
          slug: 'a',
          timestamp: 1,
          lang: 'dart',
        ),
      ], 'one'),
      post: post,
      now: goldenNow,
      key: goldenKey,
    );
    expect(known.resolved, 1);
    expect(asked, 1);
  });
}
