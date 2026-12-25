/// The guard's side of the tutor's end-to-end flow F32, one role per run.
///
/// It runs the real code on a made-up home folder, key and LeetCode. Nothing
/// leaves the machine and no window opens. The roles:
///
/// * `pool`: a fresh pool of problems
/// * `lock`: the first lock run, which makes the ledger and does not arm
/// * `harvest`: the one-minute harvest
/// * `status`: what `--status` prints
/// * `unit`: the unit that the MCP server and the snapshot show, as JSON
///
/// The tutor's `scripts/e2e_pm_world.py` builds this program and sets
/// `HOME`, `E2E_KEY`, `E2E_ROOT` (this repo), `E2E_PM_CASE` (the folder that
/// must hold `HOME`), `E2E_PM_SLUGS` (the Easy problems of prefix-sums) and
/// `E2E_AC` (the problems solved a minute ago).
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/cli_commands.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/harvest_run.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/status_unit.dart';

final Map<String, String> _env = Platform.environment;

List<String> _slugs(String name) => [
  for (final slug in (_env[name] ?? '').split(','))
    if (slug.isNotEmpty) slug,
];

Map<String, Object?> _row(
  String slug,
  String topic, {
  String difficulty = 'Easy',
}) => {
  'frontendQuestionId': '1',
  'title': slug,
  'titleSlug': slug,
  'difficulty': difficulty,
  'acRate': 50.0,
  'paidOnly': false,
  'status': null,
  'topicTags': [
    {'name': topic, 'slug': topic},
  ],
};

/// LeetCode as this flow needs it: nothing else has an answer.
Future<Answer> _post(String query, Map<String, Object?> variables) async {
  final Object? data;
  if (query.contains('recentAcSubmissionList')) {
    final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60;
    data = {
      'recentAcSubmissionList': [
        for (final (index, slug) in _slugs('E2E_AC').indexed)
          {
            'id': '9$index',
            'title': slug,
            'titleSlug': slug,
            'timestamp': '$stamp',
          },
      ],
    };
  } else if (query.contains('problemsetQuestionList')) {
    final rows = [
      for (final slug in _slugs('E2E_PM_SLUGS')) _row(slug, 'prefix-sum'),
      for (final slug in ['sq-one', 'sq-two']) _row(slug, 'stack'),
      _row('ps-medium', 'prefix-sum', difficulty: 'Medium'),
    ];
    data = {
      'problemsetQuestionList': {'questions': rows, 'total': rows.length},
    };
  } else {
    data = null;
  }
  return Answer(data: data as Map<String, Object?>?);
}

const Asker _asker = (
  post: _post,
  signIn: SignIn('e2e: signed out'),
  username: 'e2e',
);

Never _refuse(String why) {
  stderr.writeln('refused: $why');
  exit(2);
}

/// The made-up home; the real one must never be written.
GuardFiles _scratch() {
  final files = GuardFiles.real();
  final asked = _env['E2E_PM_CASE'];
  if (asked == null) _refuse('E2E_PM_CASE is not set');
  final root = Directory(asked).resolveSymbolicLinksSync();
  final home = Directory(files.home).resolveSymbolicLinksSync();
  if (!home.startsWith('$root/')) _refuse('HOME is not in E2E_PM_CASE');
  return files;
}

Future<int> main(List<String> args) async {
  final files = _scratch();
  final keyFile = _env['E2E_KEY']!;
  final key = HmacKey.read(keyFile);
  if (key == null) _refuse('no key in $keyFile');
  final data = '${_env['E2E_ROOT']}/leetcode_guard';
  final paths = (
    delayed: (
      checks: '$data/delayed_checks.json',
      curriculum: '$data/curriculum.json',
      tutor: files.tutor,
      seen: files.data('delayed_checks_seen.json'),
    ),
    phase: files.phase,
  );
  final now = DateTime.now();
  final nightStamp = '${files.home}/no-night-stamp';
  switch (args) {
    case ['pool']:
      await resolvePool(
        _post,
        files.pool,
        now: now,
        paths: paths,
        solved: SolvedKnowledge(
          auth: _asker.signIn,
          key: key,
          ledger: Ledger.load(files.ledger, key),
        ),
      );
      return exitCode = File(files.pool).existsSync() ? 0 : 1;
    case ['lock']:
      return exitCode = await cmdLock(
        RunParts(
          files: files,
          paths: paths,
          key: key,
          keyFile: keyFile,
          ask: () => _asker,
          waitForX: (_) async => true,
          sync: (_) async {},
          wasStudying: (_) => false,
          showLock: (_, _) async => _refuse('this run wants a window'),
          nightStamp: nightStamp,
          // The morning wait is for wake-alarm, which has no part in this.
          sleep: (_) async {},
        ),
        .production,
      );
    case ['harvest']:
      stdout.writeln(
        await runHarvest(
          files,
          paths: paths,
          key: key,
          clock: DateTime.now,
          open: (_) => _asker,
          nightStamp: nightStamp,
        ),
      );
    case ['status']:
      return exitCode = await Commands(
        files: files,
        paths: paths,
        key: key,
        now: now,
        out: stdout.writeln,
        open: (_) => _asker,
        nightStamp: nightStamp,
      ).status();
    case ['unit']:
      final unit = gatherUnit(
        Ledger.load(files.ledger, key),
        files: files,
        key: key,
        curriculum: Curriculum.load(paths.delayed.curriculum),
        day: Day.local(now),
      );
      stdout.writeln(jsonEncode(unitMap(unit)));
    default:
      _refuse('usage: e2e_roles pool|lock|harvest|status|unit');
  }
  return 0;
}
