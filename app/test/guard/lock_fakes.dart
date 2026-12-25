import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_model.dart';

import 'home.dart';
import 'lock_after.dart';

/// Dependencies that touch nothing outside a temporary home.
LockDeps fakeDeps({
  GuardFiles? files,
  PoolResolution? pool,
  Later? later,
  DateTime Function()? now,
  Post? post,
  int? nudgePort,
  bool preview = false,
  UnitView Function()? phase,
  HmacKey? key,
  bool writeLedger = true,
  SolveProbe probe = const SolveProbe.unknown('not asked'),
  Future<NetworkDiagnosis> Function()? diagnose,
  bool syncOnClose = false,
  bool resumeStudy = false,
  bool waitTurn = true,
}) {
  final at = files ?? tempHome();
  final clock = later ?? Later();
  return LockDeps(
    files: at,
    ledgerPath: at.ledger,
    escapePath: '${at.home}/escape.json',
    incidentPath: '${at.home}/incident.json',
    key: key,
    post: post ?? (query, variables) async => throw StateError('no network'),
    username: 'u',
    auth: const SignIn(''),
    pool:
        pool ??
        const PoolResolution(
          problems: <Problem>[],
          source: PoolSource.cache,
          notes: [],
        ),
    probe: probe,
    writeLedger: writeLedger,
    now: now ?? DateTime.now,
    uptime: () => clock.now,
    after: clock.after,
    nudgePort: nudgePort,
    preview: preview,
    phase: phase,
    diagnose: diagnose ?? () async => throw StateError('no network'),
    syncOnClose: syncOnClose,
    resumeStudy: resumeStudy,
    waitTurn: waitTurn,
  );
}

/// What was found out about the network.
NetworkDiagnosis diagnosed(NetworkVerdict verdict) =>
    NetworkDiagnosis(verdict, 'why', 0, const []);

/// The window: notes what it is told, and holds the open form.
class FakeWindow implements LockScreen {
  final List<String> events = [];

  /// Every model shown.
  final List<ViewModel> models = [];

  /// The history the open form writes to, and what it calls once accepted.
  (EscapeTracker, void Function(String reason))? form;

  @override
  void paint(ViewModel model) {
    models.add(model);
    events.add(model.unlocked ? 'unlocked' : 'locked');
  }

  @override
  void warn(String mark) => events.add('warn $mark');

  @override
  void strip(StripText? text) => events.add('strip');

  @override
  bool get formOpen => form != null;

  @override
  void openForm(EscapeTracker tracker, void Function(String reason) granted) {
    events.add('form ${tracker.policy.name}');
    form = (tracker, granted);
  }

  /// The user's account is accepted: the form closes, then says so.
  void grant() {
    final (_, granted) = form!;
    form = null;
    granted('because');
  }

  @override
  void close() => events.add('close');

  @override
  Future<bool> suspend({required bool held}) async => true;

  @override
  Future<bool> resume() async => true;
}

/// A unit with only what the lock's parts read.
class FakeUnit implements UnitView {
  new(this.unit, this.phase, this.reviewTargets);

  @override
  final String unit;
  @override
  final Phase phase;
  @override
  final List<ModuleKey> reviewTargets;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
