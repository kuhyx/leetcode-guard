import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/exit_codes.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_preview.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// Tuesday; the preview is of Wednesday.
final _now = DateTime(2026, 8, 11, 12);
final Day _tomorrow = Day(2026, 8, 12);

class _Preview {
  final GuardFiles home = tempHome();
  final asked = <String>[];
  final out = StringBuffer();
  final err = StringBuffer();
  bool x = true;
  void Function()? whileOpen;
  LockDeps? deps;
  RunKind? kind;

  Set<String> get files => {
    for (final file in Directory(home.home).listSync(recursive: true))
      if (file is File) file.path,
  };

  Future<int> go() => cmdTomorrow(
    RunParts(
      files: home,
      paths: (
        delayed: (
          checks: '${home.home}/checks.json',
          curriculum: '${home.home}/curriculum.json',
          tutor: home.tutor,
          seen: home.data('delayed_checks_seen.json'),
        ),
        phase: home.phase,
      ),
      key: goldenKey,
      ask: () =>
          (post: _post, signIn: const SignIn('no cookies'), username: 'u'),
      waitForX: (timeout) async {
        expect(timeout, Duration.zero);
        return x;
      },
      sync: (_) async => fail('a preview never syncs'),
      wasStudying: (_) => fail('a preview never resumes'),
      showLock: (deps, kind) async {
        this.deps = deps;
        this.kind = kind;
        whileOpen?.call();
        return 7;
      },
      clock: () => _now,
      out: out,
      err: err,
    ),
  );

  Future<Answer> _post(String query, Map<String, dynamic> variables) async {
    asked.add(query);
    return const Answer(transportError: 'x');
  }
}

/// A shared list that frees [day].
Map<String, Object> _free(Day day) => {
  day.key: {
    'id': day.key,
    'fields': {
      'state': ['free', '2026-08-01T10:00:00.000Z-0000-pc'],
    },
    'deleted': false,
  },
};

void main() {
  late _Preview preview;
  setUp(() {
    catchLog();
    preview = _Preview();
  });

  test('a free tomorrow has no window', () async {
    put(preview.home.freeDays, _free(_tomorrow));
    expect(await preview.go(), exitOk);
    expect(preview.out.toString(), startsWith('tomorrow Wednesday 2026-08-12'));
    expect(
      preview.out.toString(),
      endsWith('no lock tomorrow, so there is no window to show\n'),
    );
    expect(preview.deps, isNull);
  });

  test('without an X server it says so', () async {
    preview.x = false;
    expect(await preview.go(), exitNoX);
    expect(
      preview.err.toString(),
      "tomorrow's preview: no X server on <unset>; no window opened\n",
    );
    expect(preview.asked, isEmpty);
    expect(preview.deps, isNull);
  });

  test('opens a lock that can write nothing', () async {
    // Today being free changes nothing: the verdict is tomorrow's.
    put(preview.home.freeDays, _free(Day(2026, 8, 11)));
    final before = preview.files;
    preview.whileOpen = () => put(preview.home.freeDays, _free(_tomorrow));
    expect(await preview.go(), exitOk);

    final deps = preview.deps!;
    expect(preview.kind, RunKind.demo);
    expect(deps.preview, isTrue);
    expect(deps.writeLedger, isFalse);
    expect(deps.syncOnClose, isFalse);
    expect(deps.resumeStudy, isFalse);
    expect(deps.hold, isNull);
    expect(deps.nudgePort, isNull);
    expect(deps.ledgerPath, preview.home.ledger);
    expect(deps.escapePath, endsWith('/escape_history_demo.json'));
    expect(deps.incidentPath, endsWith('/network_incidents_demo.json'));
    expect(deps.now(), DateTime(2026, 8, 12, 12));
    expect(deps.phase!().unit, isNotNull);
    // The recent solves are all it asks LeetCode for.
    expect(preview.asked, [recentAcQuery]);
    expect(preview.files, before);

    // The last line is where tomorrow stands once the window is gone.
    final lines = preview.out.toString().trim().split('\n');
    expect(lines, hasLength(2));
    expect(lines.first, isNot(contains('free --')));
    expect(lines.last, contains('free --'));
  });
}
