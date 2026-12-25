import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

// The list pages, then the status of each problem asked.
Post? _poster(Map<String, dynamic>? spec) {
  if (spec == null) return null;
  return (query, variables) async {
    if (variables['titleSlug'] case final String slug) {
      if (spec['offline'] == true) {
        return const Answer(transportError: 'network error: refused');
      }
      final solved = (spec['ac'] as List<dynamic>?)?.contains(slug) ?? false;
      return Answer(
        data: {
          'question': <String, Object?>{'status': solved ? 'ac' : null},
        },
      );
    }
    final pages = spec['pages'] as List<dynamic>;
    final skip = variables['skip']! as int;
    final page = pages[skip < pages.length ? skip : pages.length - 1];
    return page == null
        ? const Answer(transportError: 'network error: refused')
        : Answer(data: <String, Object?>{'problemsetQuestionList': page});
  };
}

OrderPaths _paths(String root) => (
  delayed: (
    checks: '$root/checks.json',
    curriculum: '$root/curriculum.json',
    tutor: '$root/tutor',
    seen: '$root/seen.json',
  ),
  phase: '$root/phase.json',
);

final _now = DateTime.fromMillisecondsSinceEpoch(30 * 86400 * 1000);

void main() {
  test('resolves like Python', () async {
    catchLog();
    final rows = golden('pool_resolve').cast<Map<String, dynamic>>();
    for (final (number, row) in rows.indexed) {
      final home = tempHome();
      final root = home.data('plan');
      for (final MapEntry(:key, :value)
          in (row['files'] as Map<String, dynamic>).entries) {
        put('$root/$key', value as String);
      }
      put('$root/ledger.json', row['ledger_text'] as String);
      final found = await resolvePool(
        _poster(row['post'] as Map<String, dynamic>?),
        '$root/pool.json',
        now: _now,
        paths: _paths(root),
        solved: SolvedKnowledge(
          auth: const SignIn('auth note'),
          slugs: {...(row['solved'] as List<dynamic>).cast<String>()},
          verifyLimit: row['limit'] as int,
          key: goldenKey,
          ledger: row['ledger'] == true
              ? Ledger.load('$root/ledger.json', goldenKey)
              : null,
        ),
      );
      List<String> slugs(int? limit) => [
        for (final problem
            in limit == null ? found.problems : found.window(limit))
          problem.slug,
      ];
      final cache = File('$root/pool.json');
      expect(
        {
          'problems': slugs(null),
          'source': found.source.label,
          'notes': found.notes,
          'blocks': found.blocks != null,
          'delayed': [
            for (final (slug, at) in found.delayed) [slug, at],
          ],
          'windows': [
            for (final limit in [0, 1, 2, 4, 20]) slugs(limit),
          ],
          'written': cache.existsSync() ? cache.readAsStringSync() : null,
        },
        {
          for (final name in const [
            'problems',
            'source',
            'notes',
            'blocks',
            'delayed',
            'windows',
            'written',
          ])
            name: row[name],
        },
        reason: 'row $number',
      );
      expect(found.empty, found.problems.isEmpty);
    }
  });

  test('a broken reader costs the order, never the list', () async {
    final log = catchLog();
    final home = tempHome();
    put(home.pool, {
      'version': 1,
      'fetched_at': 30 * 86400,
      'complete': true,
      'problems': [
        {'titleSlug': 'a', 'acRate': 1, 'difficulty': 'Easy'},
      ],
    });
    final paths = _paths(home.data('plan'));
    put(paths.delayed.curriculum, {
      'units': [
        {'id': 'u', 'tags': <String>[]},
      ],
    });
    final found = await resolvePool(
      null,
      home.pool,
      now: _now,
      paths: paths,
      solved: _Broken(),
    );
    expect(found.problems.single.slug, 'a');
    expect(found.blocks, isNull);
    expect(log.last, contains('acceptance order'));
  });
}

// The key is read once for the cache, then by the ordering.
class _Broken extends SolvedKnowledge {
  new() : super(auth: const SignIn('note'));

  var _reads = 0;

  @override
  HmacKey? get key => _reads++ == 0 ? null : throw StateError('broken');
}
