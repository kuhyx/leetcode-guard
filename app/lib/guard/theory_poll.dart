/// Pays for time with the tutor (`_theory_credit.py`).
///
/// 12 minutes are a credit, `theory:<day>:<n>`; `theory_bonus.dart` has the
/// others. A credit is never taken back. When an input cannot be checked,
/// nothing is paid, and nothing here may throw: a mistake costs the credit,
/// never the lock.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory_bonus.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:leetcode_guard/guard/unit_finish.dart';

/// What one look saw and paid.
class TheoryPoll {
  /// The phase [state]; null when an input could not be read.
  const new({this.state, this.minutes = 0, this.minted = const []});

  /// Where he stands.
  final PhaseState? state;

  /// Today's minutes that pay.
  final int minutes;

  /// The new credits.
  final List<LedgerEntry> minted;
}

/// The minute credits that [pool] earns on [day] and [ledger] lacks.
List<LedgerEntry> dueCredits(
  Ledger ledger,
  PhaseState state,
  MinutePool pool, {
  required Day day,
  required EntryMaker maker,
}) {
  final label = creditLabel(state);
  final prefix = minuteCreditPrefix(day);
  final today = mintedToday(ledger, day);
  final fresh = <LedgerEntry>[];
  var number = today.length;
  final due = pool.total ~/ minutesPerCredit;
  for (var nth = mintedFor(today, label) + 1; nth <= due; nth++) {
    do {
      number++;
    } while (ledger.has('$prefix$number'));
    final minutes = nth * minutesPerCredit;
    fresh.add(
      maker.theory('$prefix$number', day, {
        'unit': label,
        'minutes': '$minutes',
        'reviews': '${max(0, minutes - pool.lessons)}',
      }),
    );
  }
  return fresh;
}

/// How many of today's [minutes] count to the next credit. All 12 means that
/// one is due and not yet written.
int minutesIntoCredit(
  Ledger ledger,
  PhaseState state,
  int minutes, {
  required Day day,
}) {
  final have = mintedFor(mintedToday(ledger, day), creditLabel(state));
  return (minutes - minutesPerCredit * have).clamp(0, minutesPerCredit);
}

/// How many tutor credits [day] has, and what all of them are worth.
({int today, int total}) theoryCredits(Ledger ledger, Day day) {
  final paid = ledger
      .ofKind(Kind.credit)
      .where(
        (entry) =>
            entry.detail['source'] == Source.theory && ledger.trusts(entry),
      );
  return (
    today: paid.where((entry) => entry.day == day.key).length,
    total: paid.fold(0, (sum, entry) => sum + entry.amount),
  );
}

/// Finds the phase, writes it for the tutor, and adds what is due to [ledger]
/// and to its file.
TheoryPoll pollTheory(
  Ledger ledger, {
  required GuardFiles files,
  required HmacKey? key,
  required Curriculum? curriculum,
  required Day day,
  required DateTime now,
}) {
  try {
    final tutor = TutorFiles(files.tutor, key);
    final list = ProblemPool.load(files.pool, key);
    final state = gatherPhase(
      ledger: ledger,
      curriculum: curriculum,
      pool: list,
      tutor: tutor,
    );
    if (state == null) return const TheoryPoll();
    final phaseFile = PhaseFile(files.phase, key);
    final before = phaseFile.read();
    phaseFile.write(state, day: day, now: now);
    _recordFinishes(
      UnitFinish(
        ledger: ledger,
        curriculum: curriculum!,
        pool: list,
        files: files,
        key: key,
        now: now,
      ),
      state,
    );
    final maker = EntryMaker(now: now, key: key);
    final bonus = TheoryBonus(
      ledger: ledger,
      day: day,
      maker: maker,
      tutor: tutor,
    );
    final fresh = bonus.cleared(state);
    final pool = payingPool(
      state,
      ledger,
      day: day,
      curriculum: curriculum,
      tutor: tutor,
      phaseFile: phaseFile,
    );
    final minted = [
      ...fresh,
      if (pool != null) ...[
        ...dueCredits(ledger, state, pool, day: day, maker: maker),
        ...bonus.finished(state, before, curriculum),
        ...bonus.redone(state, before),
      ],
    ];
    if (minted.isNotEmpty) {
      ledger
        ..append(minted)
        ..save(files.ledger);
      guardLog('theory: ${minted.length} credit(s) for ${state.unit}');
    }
    return TheoryPoll(state: state, minutes: pool?.total ?? 0, minted: minted);
  } on Object catch (error, trace) {
    guardLog('theory poll failed: $error\n$trace');
    return const TheoryPoll();
  }
}

/// Apart, so that a mistake here costs no credit.
void _recordFinishes(UnitFinish finish, PhaseState state) {
  try {
    finish.record(state);
  } on Object catch (error, trace) {
    guardLog('unit finish not recorded: $error\n$trace');
  }
}
