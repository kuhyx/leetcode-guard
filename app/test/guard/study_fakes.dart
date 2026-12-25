import 'dart:async';

import 'package:leetcode_guard/guard/balance.dart';
import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/guard/study_restart.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_phase.dart';

class FakeScreen implements LockScreen {
  new(this.events);
  final List<String> events;
  bool down = true;
  bool up = true;
  bool breaks = false;
  StripText? shown;
  int paints = 0;

  @override
  Future<bool> suspend({required bool held}) async {
    events.add(held ? 'suspend held' : 'suspend');
    if (breaks) throw StateError('suspend');
    return down;
  }

  @override
  Future<bool> resume() async {
    events.add('resume');
    if (breaks) throw StateError('resume');
    return up;
  }

  @override
  void strip(StripText? text) {
    paints++;
    if (text == null) events.add('strip down');
    if (text != null && shown == null) events.add('strip up');
    shown = text;
  }

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeMarker implements StudyMarker {
  new(this.events);
  final List<String> events;

  @override
  bool write(Day day) {
    events.add('marker ${day.key}');
    return true;
  }

  @override
  void clear() => events.add('marker clear');

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHold implements ScreenHold {
  new(this.events);
  final List<String> events;
  bool isReady = true;
  bool starts = true;
  bool raises = false;

  /// The end of the child of the latest start.
  Completer<int>? last;

  @override
  TutorTask? task;

  @override
  Child? process;

  @override
  bool get active => process != null && process!.poll() == null;

  @override
  bool get hasTab => false;

  @override
  Future<bool> ready() async {
    events.add('ready');
    return isReady;
  }

  Child? _start(String what) {
    events.add('hold $what');
    task = null;
    if (raises) throw StateError('hold');
    if (!starts) return process = null;
    last = Completer<int>();
    return process = Child(last!.future);
  }

  @override
  Future<Child?> start(String url) async => _start('url $url');

  @override
  Future<Child?> startTutor(String route, TutorTask? task) async {
    final child = _start('tutor $route');
    if (child != null) this.task = task;
    return child;
  }

  @override
  void stop() {
    events.add('hold stop');
    process = null;
    task = null;
  }

  @override
  Future<void> giveUp() async {
    events.add('hold giveUp');
    process = null;
    task = null;
  }

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHost implements LockHost {
  new(
    GuardFiles files, {
    ScreenHold? hold,
    bool demo = false,
    List<String>? events,
  }) : events = events ?? <String>[],
       run = RunState(demo: demo, started: Duration.zero) {
    screen = FakeScreen(this.events);
    deps = LockDeps(
      files: files,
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
      now: () => DateTime(2026, 12, 25, 12),
      uptime: () => clock,
      after: (delay, body) => pending.add(body),
      hold: hold,
    );
  }

  final List<String> events;
  final pending = <void Function()>[];
  Duration clock = Duration.zero;

  @override
  late final LockDeps deps;

  @override
  late final FakeScreen screen;

  @override
  final RunState run;

  @override
  Ledger ledger = Ledger(keyReadable: false);

  @override
  ViewModel model = modelOf(const PhaseScreen());

  @override
  DueRead? review;

  @override
  bool remembersStudy = true;

  @override
  bool verifying = false;

  @override
  bool get bellDown => false;

  @override
  GateDecision decision() => GateDecision(
    state: GateState.freeDay,
    day: Day(2026, 12, 25),
    cost: 2,
    balance: const Balance(credits: 0, charged: 0, discounted: 0, solves: {}),
    debt: Debt.none,
    reason: '',
    needed: 2,
  );

  @override
  void say(String message, {String? url}) =>
      events.add('say ${message.split(' (').first} ${url ?? ''}'.trimRight());

  @override
  void fallOpenReview() => events.add('fallOpen');

  @override
  void learnUnavailable(String reason) => events.add('learnUnavailable');

  /// One round of what was asked to run later.
  void runPending() {
    final batch = [...pending];
    pending.clear();
    for (final body in batch) {
      body();
    }
  }
}

ViewModel modelOf(PhaseScreen screen) => ViewModel(
  headline: '',
  balanceLine: '',
  statusLine: '',
  notes: const [],
  problems: const [],
  unlocked: false,
  showEscape: false,
  screen: screen,
);
