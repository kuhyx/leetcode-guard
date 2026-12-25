import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/network_incident.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('a lock touches no network and no desktop unless it is asked', () async {
    final home = tempHome();
    final deps = LockDeps(
      files: home,
      ledgerPath: 'ledger',
      escapePath: 'escapes',
      incidentPath: 'incidents',
      key: null,
      post: (query, variables) => throw UnimplementedError(),
      username: 'kuhy',
      auth: const SignIn('signed out'),
      pool: const PoolResolution(
        problems: [],
        source: PoolSource.live,
        notes: [],
      ),
      probe: const SolveProbe.unknown('not asked'),
    );
    expect(
      [deps.nudgePort, deps.phase, deps.hold, deps.syncOnClose],
      [null, null, null, false],
    );
    expect([deps.resumeStudy, deps.preview], [false, false]);
    expect([deps.writeLedger, deps.waitTurn], [true, true]);
    final before = deps.uptime();
    var rang = false;
    deps.after(Duration.zero, () => rang = true);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(rang, isTrue);
    expect(deps.uptime(), greaterThan(before));
  });

  test('a demo asks LeetCode more often, as in Python', () {
    final python = golden('poll_intervals').single as Json;
    RunState run({required bool demo}) =>
        RunState(demo: demo, started: Duration.zero);
    expect(run(demo: true).interval.inMilliseconds, python['demo']);
    expect(run(demo: false).interval.inMilliseconds, python['real']);
    expect(run(demo: false).closed, isFalse);
  });

  test('the two ways out are counted apart', () {
    final home = tempHome();
    final kit = EscapeKit(
      ordinary: EscapeTracker(guardEscape, home.data('a'), null),
      incidents: EscapeTracker(incidentEscape, home.data('b'), null),
    );
    final python = golden('incident_escape').single as Json;
    final EscapePolicy(:name, :perWeek, :perMonth, :perQuarter) =
        kit.incidents.policy;
    expect([
      name,
      perWeek,
      perMonth,
      perQuarter,
      incidentEscape.lockoutSeconds,
    ], python['limits']);
    expect([
      EscapePolicy.reasonLength,
      EscapePolicy.shownReasons,
    ], python['form']);
    expect(kit.ordinary.policy.name, 'cannot-grind');
  });

  test('an outage is forgotten as a whole', () {
    final outage = OutageState()
      ..diagnosis = const NetworkDiagnosis(
        NetworkVerdict.localOffline,
        '',
        0,
        [],
      )
      ..note = 'offline'
      ..policy = const IncidentPolicy('offline')
      ..since = Duration.zero
      ..clear();
    expect([
      outage.diagnosis,
      outage.note,
      outage.policy,
      outage.since,
    ], everyElement(isNull));
  });
}
