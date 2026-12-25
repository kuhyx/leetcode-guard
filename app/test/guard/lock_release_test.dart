import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_release.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'lock_after.dart';
import 'lock_fakes.dart';

const EscapeDraft _account = (
  reason: 'r',
  onset: 'o',
  severity: 5,
  description: 'd',
);

/// A lock's ways out, and what they did.
class _Case {
  new({Future<NetworkDiagnosis> Function()? diagnose}) {
    deps = fakeDeps(
      later: later,
      now: () => DateTime.utc(2026, 8, 10, 12),
      key: goldenKey,
      diagnose: diagnose,
    );
    ways = WaysOut(
      deps,
      run,
      window,
      blind: () => blind,
      settle: (source) => left.add('settle $source'),
      release: () => left.add('release'),
    );
  }

  final later = Later();
  final window = FakeWindow();
  final run = RunState(demo: false, started: Duration.zero);
  final left = <String>[];
  Duration blind = Duration.zero;
  late final LockDeps deps;
  late final WaysOut ways;

  void useUp() => ways.kit.ordinary.record(_account, today: _today);
}

final Day _today = utcDay(DateTime.utc(2026, 8, 10));

void main() {
  setUp(catchLog);

  test('three minutes without an answer ask whose fault it is', () {
    final it = _Case()..blind = const Duration(seconds: 179);
    expect(it.ways.blindLongEnough, isFalse);
    it.blind = const Duration(seconds: 180);
    expect(it.ways.blindLongEnough, isTrue);
  });

  test("LeetCode's own outage settles the day and unlocks", () async {
    final it = _Case(
      diagnose: () async => diagnosed(NetworkVerdict.remoteOutage),
    );
    await it.ways.handleOutage();
    expect(it.left, ['settle ${Source.outage}', 'release']);
    expect(it.ways.outage.note, isNotNull);
  });

  test('a reachable LeetCode only gets a note, asked once', () async {
    var asked = 0;
    final it = _Case(
      diagnose: () async {
        asked++;
        return diagnosed(NetworkVerdict.online);
      },
    );
    await it.ways.handleOutage();
    await it.ways.handleOutage();
    expect(asked, 1);
    expect(it.left, isEmpty);
    expect(it.ways.outage.note, isNotNull);
    expect(it.ways.incidentFormDue, isFalse);
    it.ways.clearOutage();
    expect(it.ways.outage.note, isNull);
    await it.ways.handleOutage();
    expect(asked, 2);
  });

  test('an offline machine unlocks by its form, budget or not', () async {
    final it = _Case(
      diagnose: () async => diagnosed(NetworkVerdict.localOffline),
    )..useUp();
    expect(it.ways.offered, isFalse);
    await it.ways.handleOutage();
    expect(it.left, isEmpty);
    await it.later.pass(const Duration(seconds: 299));
    expect(it.ways.offered, isFalse);
    await it.later.pass(const Duration(seconds: 1));
    expect(it.ways.offered, isTrue);
    it.ways
      ..open()
      ..open();
    expect(it.window.events, ['form network-incident']);
    it.window.grant();
    expect(it.left, ['settle ${Source.networkIncident}', 'release']);
  });

  test('the ordinary form is offered at once, while its budget lasts', () {
    final it = _Case();
    expect(it.ways.offered, isTrue);
    it.ways.open();
    expect(it.window.events, ['form cannot-grind']);
    it.window.grant();
    expect(it.left, ['settle ${Source.escape}', 'release']);
    it
      ..useUp()
      ..blind = const Duration(hours: 1);
    expect(it.ways.offered, isFalse);
  });

  test('a failed look is tried again; a closed lock is left alone', () async {
    var fails = true;
    final it = _Case(
      diagnose: () async => fails
          ? throw StateError('no sockets')
          : diagnosed(NetworkVerdict.remoteOutage),
    );
    await it.ways.handleOutage();
    expect(it.ways.outage.diagnosis, isNull);
    it.run.closed = true;
    fails = false;
    await it.ways.handleOutage();
    expect(it.left, isEmpty);
    it.ways.clearOutage();
  });
}
