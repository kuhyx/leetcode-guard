import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/lock_claims.dart';
import 'package:leetcode_guard/guard/lock_turn.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

typedef _Row = Map<String, dynamic>;

Duration _time(Object? seconds) =>
    Duration(microseconds: ((seconds! as num) * 1e6).round());

Arbiter _arbiter(
  String folder, {
  String app = 'leetcode_guard',
  int rank = rankLeetcodeGuard,
}) {
  final arbiter = Arbiter(
    app,
    rank,
    grab: 'global',
    disableVt: true,
    runtimeDir: folder,
  );
  addTearDown(arbiter.release);
  return arbiter;
}

/// An arbiter that finds what a golden line says.
class _Scripted extends Arbiter {
  new(this.looks, String folder)
    : super(
        'leetcode_guard',
        rankLeetcodeGuard,
        grab: 'global',
        disableVt: true,
        runtimeDir: folder,
      );

  final List<List<dynamic>> looks;

  @override
  List<Claim> live() => [
    claim,
    for (final [app as String, rank as int]
        in (looks.length > 1 ? looks.removeAt(0) : looks[0])
            .cast<List<dynamic>>())
      Claim(
        app: app,
        rank: rank,
        pid: 1,
        started: 's',
        grab: 'global',
        disableVt: true,
        instanceId: app,
      ),
  ];
}

/// The first Python that has gatelock: a pyenv or a venv earlier on the PATH may be without it.
final String _python = ['python3', '/usr/bin/python3'].firstWhere(
  (python) => Process.runSync(python, ['-c', 'import gatelock']).exitCode == 0,
  orElse: () => fail('no python3 here can import gatelock (see install.sh)'),
);

/// The Python arbiter of another process.
class _Python {
  new _(this._process, this._answers);

  static Future<_Python> start(String folder, String app, int rank) async {
    final process = await Process.start(
      _python,
      ['../scripts/arbiter_peer.py', folder, app, '$rank'],
      environment: {'GATELOCK_RUNTIME_DIR': folder},
    );
    addTearDown(process.kill);
    unawaited(process.stderr.transform(utf8.decoder).forEach(stderr.write));
    return _Python._(
      process,
      StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ),
    );
  }

  final Process _process;
  final StreamIterator<String> _answers;

  Future<Object?> call(String command) async {
    _process.stdin.writeln(command);
    expect(await _answers.moveNext(), isTrue, reason: command);
    return jsonDecode(_answers.current);
  }

  Future<void> kill() async {
    _process.kill(ProcessSignal.sigkill);
    await _process.exitCode;
  }
}

String _mode(String path) =>
    (File(path).statSync().mode & 0x1FF).toRadixString(8);

void main() {
  test('waits, gives up and speaks as Python does', () async {
    for (final row in golden('turn_waits').cast<_Row>()) {
      final log = catchLog();
      var clock = Duration.zero;
      final result = await waitForTurn(
        _Scripted(
          (row['looks'] as List).cast<List<dynamic>>().toList(),
          tempHome().home,
        ),
        timing: QueueTiming(
          grace: _time(row['grace']),
          poll: _time(row['poll']),
          deadline: _time(row['deadline']),
        ),
        timebase: Timebase(
          now: () => clock,
          sleep: (time) async => clock += time,
        ),
      );
      expect(result.waited, _time(row['waited_seconds']), reason: '$row');
      expect(result.blockedBy, row['blocked_by']);
      expect(result.timedOut, row['timed_out']);
      expect(log, row['log']);
    }
  });

  test('has real time and Python values by default', () async {
    const timing = QueueTiming();
    expect(timing.grace, const Duration(milliseconds: 1500));
    expect(timing.poll.inSeconds, 2);
    expect(timing.deadline.inHours, 6);
    final result = await waitForTurn(
      _arbiter(tempHome().home),
      timing: const QueueTiming(grace: Duration(milliseconds: 1)),
    );
    expect(result.blockedBy, isEmpty);
    expect(result.waited, greaterThan(Duration.zero));
  });

  test('publishes, holds and releases', () {
    final folder = '${tempHome().home}/run';
    final first = _arbiter(folder)..publish();
    expect(
      first.claimPath,
      '$folder/claims/0125-$pid-${first.claim.instanceId}.json',
    );
    expect(first.claim.instanceId, matches(r'^[0-9a-f]{12}4[0-9a-f]{19}$'));
    expect(File(first.claimPath).readAsStringSync(), first.claim.toJson());
    expect(first.acquireHolder(), isTrue);
    expect(first.acquireHolder(), isTrue);
    final second = _arbiter(folder);
    expect(second.acquireHolder(), isFalse);
    final holder = File('$folder/holder.lock');
    expect(holder.readAsStringSync(), first.claim.toJson());
    first
      ..release()
      ..release();
    expect(File(first.claimPath).existsSync(), isFalse);
    expect(second.acquireHolder(), isTrue);
    expect(holder.readAsStringSync(), second.claim.toJson());
  });

  test('goes on unpublished when its claim is locked', () {
    final folder = tempHome().home;
    final log = catchLog();
    _arbiter(folder)
      ..publish()
      ..publish();
    expect(log.single, contains('continuing unpublished'));
  });

  test('takes the folder of the machine when given none', () {
    // Nothing is written there: only the name is asked for.
    final arbiter = Arbiter('a', 1, grab: 'none', disableVt: false);
    expect(arbiter.runtimeDir, defaultRuntimeDir());
  });

  test('waits for a Python process that holds the screen', () async {
    final folder = tempHome().home;
    final python = await _Python.start(folder, 'screen_locker', 200);
    await python('publish');
    expect(await python('acquire'), isTrue);
    final theirs = (await python('live'))! as List;

    final ours = _arbiter(folder)..publish();
    final seen = strongerClaims(ours);
    expect([for (final c in seen) c.toJson()], theirs);
    expect(ours.acquireHolder(), isFalse);
    expect(
      File('$folder/holder.lock').readAsStringSync(),
      theirs.single,
      reason: 'the loser must leave the holder file alone',
    );
    final theirFile = Directory('$folder/claims')
        .listSync()
        .map((e) => e.path)
        .singleWhere((path) => path != ours.claimPath);
    expect(_mode(ours.claimPath), _mode(theirFile));

    var polls = 0;
    final log = catchLog();
    final result = await waitForTurn(
      ours,
      timing: const QueueTiming(poll: Duration(milliseconds: 10)),
      timebase: Timebase(
        sleep: (_) async {
          if (++polls == 3) await python('release');
        },
      ),
    );
    expect(polls, 3);
    expect(result.blockedBy, ['screen_locker']);
    expect(log.last, contains('arming now'));
    expect(ours.acquireHolder(), isTrue);
  });

  test('makes a Python process wait, and Python reads its claim', () async {
    final folder = tempHome().home;
    final ours = _arbiter(folder, app: 'żółw "dart"', rank: 300)..publish();
    expect(ours.acquireHolder(), isTrue);
    final python = await _Python.start(folder, 'screen_locker', 200);
    await python('publish');
    expect(await python('acquire'), isFalse);
    expect(await python('stronger'), [ours.claim.toJson()]);
    expect(await python('holder'), ours.claim.toJson());

    var done = false;
    final waiting = python('wait').whenComplete(() => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(done, isFalse);
    ours.release();
    final result = (await waiting)! as _Row;
    expect(result['blocked_by'], ['żółw "dart"']);
    expect(result['timed_out'], isFalse);
    expect(await python('acquire'), isTrue);
  });

  test('removes the claim of a Python process that was killed', () async {
    final folder = tempHome().home;
    final python = await _Python.start(folder, 'wake_alarm', 300);
    await python('publish');
    final ours = _arbiter(folder)..publish();
    expect(strongerClaims(ours), hasLength(1));
    await python.kill();
    expect(strongerClaims(ours), isEmpty);
    expect(Directory('$folder/claims').listSync(), hasLength(1));
  });
}
