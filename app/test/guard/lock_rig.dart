import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_kinds.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/lock_session.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/queries.dart';

import 'golden.dart';
import 'home.dart';
import 'lock_after.dart';
import 'lock_fakes.dart';
import 'lock_rig_fakes.dart';

export 'lock_rig_fakes.dart';

/// Lets the file work of a poll end.
Future<void> settle() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
  await pumpEvents();
}

/// The four problems of the golden runs.
const rigPool = PoolResolution(
  problems: [
    Problem(
      slug: 'slug-one',
      difficulty: 'Easy',
      acceptance: 50,
      number: '1',
      title: 'T one',
    ),
    Problem(
      slug: 'slug-two',
      difficulty: 'Easy',
      acceptance: 50,
      number: '2',
      title: 'T two',
    ),
    Problem(
      slug: 'slug-three',
      difficulty: 'Easy',
      acceptance: 50,
      number: '3',
      title: 'T three',
    ),
    Problem(
      slug: 'slug-x',
      difficulty: 'Easy',
      acceptance: 50,
      number: '4',
      title: 'T x',
    ),
  ],
  source: PoolSource.cache,
  notes: [],
);

/// One lock over a temporary home, driven one poll at a time.
class Rig {
  new({
    RunKind kind = RunKind.production,
    bool preview = false,
    String? ledger,
    GuardFiles? home,
    DateTime? at,
    String? curriculum,
    LockExtras? extras,
    bool resumeStudy = false,
    bool syncOnClose = false,
    bool Function()? paid,
    Map<String, Object>? escapes,
    PoolResolution pool = rigPool,
    this.other,
    Map<String, String>? environment,
  }) : home = home ?? tempHome(),
       at = at ?? DateTime.utc(2026, 8, 10, 12).toLocal() {
    if (ledger != null) put(this.home.ledger, ledger);
    final keyFile = '${this.home.home}/key';
    put(keyFile, 'secret');
    escapes?.forEach((name, json) => put('${this.home.home}/$name', json));
    deps = fakeDeps(
      files: this.home,
      pool: pool,
      later: later,
      now: now,
      post: _post,
      key: goldenKey,
      preview: preview,
      writeLedger: !preview,
      diagnose: () async => diagnosed(verdict),
      resumeStudy: resumeStudy,
      syncOnClose: syncOnClose,
    );
    final given =
        extras ??
        LockExtras(
          curriculum: curriculum,
          keyFile: keyFile,
          environment: environment,
          morning: (_) async => null,
          onWrite: () => writes++,
        );
    StudyMode make(LockHost host) => study;
    session = paid == null
        ? sessionFor(kind, deps, window, study: make, extras: given)
        : EveningSession(
            deps,
            RunState(demo: false, started: deps.uptime()),
            window,
            study: make,
            extras: given,
            paid: paid,
          );
  }

  final GuardFiles home;

  /// Answers what is not the list of solves; null is no answer to any of it.
  final Answer? Function(Map<String, dynamic> variables)? other;

  final DateTime at;
  final Later later = Later();
  final RigWindow window = RigWindow();
  final FakeStudy study = FakeStudy();

  late final LockDeps deps;
  late final LockSession session;

  /// What a diagnosis finds.
  NetworkVerdict verdict = NetworkVerdict.online;

  /// How long `wait` has let the wall clock run.
  Duration waited = Duration.zero;

  /// How often the ledger's file was said to have changed.
  int writes = 0;

  /// The exit code, once the lock has let go.
  int? code;

  Completer<Answer>? _pending;

  DateTime now() => at.add(waited);

  Future<Answer> _post(String query, Map<String, dynamic> variables) {
    if (query != recentAcQuery) {
      return Future.syncValue(
        other?.call(variables) ?? const Answer(transportError: 'x'),
      );
    }
    return (_pending = Completer()).future;
  }

  /// Arms, with the first check still unanswered.
  Future<void> arm() async {
    unawaited(session.arm().then((got) => code = got));
    await settle();
  }

  /// Answers one check with [ids]; null is no answer.
  Future<void> poll(List<String>? ids) async {
    if (_pending == null) {
      if (session.released) {
        // Time would end the linger and close the window.
        session.poller.poke();
        await pumpEvents();
      } else {
        await later.pass(session.run.interval);
      }
    }
    final asked = _pending;
    if (asked == null) return;
    _pending = null;
    asked.complete(
      ids == null
          ? const Answer(transportError: 'x')
          : Answer(
              data: {
                'recentAcSubmissionList': [
                  for (final (n, id) in ids.indexed)
                    {
                      'id': id,
                      'title': 'T $id',
                      'titleSlug': 'slug-$id',
                      'timestamp': '${1786350000 + n}',
                      'lang': 'python3',
                    },
                ],
              },
            ),
    );
    await settle();
  }

  Future<void> wait(Duration by) async {
    waited += by;
    await later.pass(by);
    await settle();
  }

  /// The ledger's file, as it is now.
  String get text => File(home.ledger).existsSync()
      ? File(home.ledger).readAsStringSync()
      : '';

  /// The sources of the charges in the file.
  List<String> get charges => [
    for (final row in Ledger.load(home.ledger, goldenKey).entries.values)
      if (row.kind == 'charge') '${row.detail['source']}',
  ];
}
