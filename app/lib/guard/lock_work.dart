/// The ledger side of the lock: ask, credit, decide, write
/// (`_poll_worker.py`, `_lock_theory.py`, `_lock_progress.py`).
///
/// The harvester and the sync write the same file, so everything here reads it
/// right before it writes, with no `await` between the two.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/difficulty_resolve.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/gate_progress.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/harvest.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/lock_phase.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/theory_poll.dart';

/// What one poll did with the files.
class PolledWork {
  /// Without a [decision] the files could not be handled.
  const new({this.gained = false, this.decision, this.counts, this.phase});

  /// Whether a solve was credited.
  final bool gained;

  /// The verdict after that.
  final GateDecision? decision;

  /// The dots of the study strip for [decision]; null when unlocked.
  final ({int hollow, int? filled})? counts;

  /// The unit and the due cards; null when unlocked.
  final PhaseRead? phase;
}

/// Owns the one [Ledger] of the lock.
class LockWork {
  /// Reads the ledger. The harvester stands aside while a lock is up, so
  /// without the [curriculum] file no minute with the tutor would pay.
  /// [onWrite] runs after every change of the file. [mirror] shows the file
  /// and nothing else: for a lock that never writes it.
  new(this.deps, this.run, {this.curriculum, this.onWrite, this.mirror = false})
    : ledger = Ledger.load(deps.ledgerPath, deps.key);

  /// What the lock is given.
  final LockDeps deps;

  /// This run.
  final RunState run;

  /// The path of the shipped `curriculum.json`; null pays no minutes with the
  /// tutor.
  final String? curriculum;

  /// Told of every change of the ledger's file.
  final void Function()? onWrite;

  /// Whether each poll starts from the file alone.
  final bool mirror;

  /// The credits and charges.
  Ledger ledger;

  ({Day day, Ledger ledger, int rows, GateDecision verdict})? _decided;

  /// Notes the old solves of a brand-new ledger as worth nothing, so that the
  /// first run still gates.
  void seed() {
    if (!deps.writeLedger || !needsSeeding(ledger)) return;
    _write((now, day) {
      seedLedger(
        ledger,
        deps.probe,
        day: day,
        make: EntryMaker(now: now, key: deps.key),
        path: deps.ledgerPath,
      );
    });
  }

  /// Asks LeetCode, and prices what it lists before anything is credited.
  ///
  /// A check that throws is an answer too, "could not ask": it must count as
  /// blind time, or a bad cookie leaves a lock without a way out.
  Future<SolveProbe> check() async {
    try {
      final probe = await fetchRecentAc(deps.post, deps.username);
      if (deps.writeLedger) {
        await resolveProbe(
          deps.files,
          probe,
          post: deps.post,
          now: deps.now(),
          key: deps.key,
        );
      }
      return probe;
    } on Object catch (error, trace) {
      guardLog('the solve check raised, taken as unanswered: $error\n$trace');
      return const SolveProbe.unknown('the solve check crashed -- see the log');
    }
  }

  /// Everything a poll does with files. Never throws: a failure is logged, and
  /// the caller decides again without the credits.
  PolledWork prepare(SolveProbe probe, PhaseReader phases) {
    _decided = null;
    try {
      // Before the file is read: the harvester may have credited it already.
      final gained =
          deps.writeLedger &&
          probe.submissions.any((solve) => !ledger.has('ac:${solve.id}'));
      _readAgain();
      if (deps.writeLedger) _credit(probe);
      final decision = decideAndWrite();
      if (!decision.state.locked) {
        return PolledWork(gained: gained, decision: decision);
      }
      return PolledWork(
        gained: gained,
        decision: decision,
        counts: stripCounts(ledger, decision, files: deps.files, key: deps.key),
        phase: phases.readNow(),
      );
    } on Object catch (error, trace) {
      guardLog(
        "the poll's disk work failed; deciding without it: $error\n$trace",
      );
      return const PolledWork();
    }
  }

  void _readAgain() {
    final file = Ledger.load(deps.ledgerPath, deps.key);
    if (mirror) {
      ledger = file;
    } else {
      ledger.append(file.entries.values);
    }
  }

  /// Runs [body] and says so when it added rows.
  void _write(void Function(DateTime now, Day day) body) {
    final before = ledger.entries.length;
    final now = deps.now();
    body(now, Day.local(now));
    if (ledger.entries.length != before) onWrite?.call();
  }

  void _credit(SolveProbe probe) => _write((now, day) {
    final make = EntryMaker(now: now, key: deps.key);
    commitHarvest(
      ledger,
      harvest(ledger, probe, day: day, make: make),
      deps.ledgerPath,
    );
    // The demo's ledger is thrown away, but the tutor's phase file is real.
    if (run.demo) return;
    final path = curriculum;
    pollTheory(
      ledger,
      files: deps.files,
      key: deps.key,
      curriculum: path == null ? null : Curriculum.load(path),
      day: day,
      now: now,
    );
  });

  GateDecision _decide() {
    final now = deps.now();
    return decideToday(
      ledger,
      day: Day.local(now),
      now: now,
      key: deps.key,
      files: deps.files,
      demo: run.demo && !deps.preview,
    );
  }

  /// Decides the day and writes what follows: the charge of an unlocked day,
  /// or how far a locked one has come.
  GateDecision decideAndWrite() {
    var verdict = _decide();
    if (deps.writeLedger) {
      _write((now, day) {
        if (!verdict.state.locked) {
          if (verdict.charge != null) {
            verdict.apply(ledger, deps.ledgerPath);
            verdict = _decide();
          }
        } else if (!run.demo) {
          applyProgress(
            ledger,
            verdict,
            deps.ledgerPath,
            now: now,
            files: deps.files,
            key: deps.key,
          );
        }
      });
    }
    _decided = (
      day: verdict.day,
      ledger: ledger,
      rows: ledger.entries.length,
      verdict: verdict,
    );
    return verdict;
  }

  /// The last poll's verdict, while the day and the ledger are the same.
  GateDecision? get standing => switch (_decided) {
    (:final day, ledger: final seen, :final rows, :final verdict)
        when day == Day.local(deps.now()) &&
            identical(seen, ledger) &&
            rows == ledger.entries.length =>
      verdict,
    _ => null,
  };

  /// Today's verdict. Writes nothing.
  GateDecision decision() => standing ?? _decide();

  /// Marks today as paid by [source], at full cost, unless it is settled.
  void settle(String source) {
    if (!deps.writeLedger) return;
    _readAgain();
    _write((now, day) {
      final charge = EntryMaker(
        now: now,
        key: deps.key,
      ).charge(day, source: source);
      if (ledger.append([charge]) > 0) ledger.save(deps.ledgerPath);
    });
  }
}
