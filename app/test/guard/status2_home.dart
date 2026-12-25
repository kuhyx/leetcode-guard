import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';

import 'home.dart';

/// Where the goldens' homes keep the plan.
OrderPaths pathsOf(GuardFiles home) => (
  delayed: (
    checks: '${home.home}/plan/checks.json',
    curriculum: '${home.home}/plan/curriculum.json',
    tutor: home.tutor,
    seen: home.data('delayed_checks_seen.json'),
  ),
  phase: home.phase,
);

/// A temporary home holding the files of a golden [row].
GuardFiles homeOf(Map<String, dynamic> row) {
  final home = tempHome();
  for (final MapEntry(:key, :value)
      in (row['files'] as Map<String, dynamic>).entries) {
    put('${home.home}/$key', value as String);
  }
  return home;
}

/// The moment of a golden [row].
DateTime momentOf(Map<String, dynamic> row) =>
    DateTime.fromMillisecondsSinceEpoch(row['now'] as int, isUtc: true);
