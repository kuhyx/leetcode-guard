/// The tutor's `GET /api/theory`: LeetCode's theory accounting for its lesson
/// bar (`_web_theory.py`). Read-only, and built from signed inputs only.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory_poll.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// The `{"theory": {...}}` answer for [now]. Never throws.
///
/// A field that cannot be checked is null, never 0; `checked` is true only
/// when none is.
Map<String, Object?> theoryPayload({
  required GuardFiles files,
  required HmacKey? key,
  required Curriculum? curriculum,
  required DateTime now,
}) {
  final day = Day.local(now);
  var block = _unknown(day);
  try {
    // Filled aside: a failure halfway answers nothing, not half.
    final filled = _unknown(day);
    _fill(filled, files, key, curriculum, day, now);
    block = filled;
  } on Object catch (error, trace) {
    guardLog('theory route failed, answering null: $error\n$trace');
  }
  block['checked'] = block.entries.every(
    (field) => field.key == 'checked' || field.value != null,
  );
  return {'theory': block};
}

Map<String, Object?> _unknown(Day day) => {
  'checked': false,
  'day': day.key,
  'unit': null,
  'phase': null,
  'minutes_today': null,
  'minutes_into_credit': null,
  'minutes_per_credit': minutesPerCredit,
  'credits_today': null,
  'needed': null,
};

void _fill(
  Map<String, Object?> block,
  GuardFiles files,
  HmacKey? key,
  Curriculum? curriculum,
  Day day,
  DateTime now,
) {
  final ledger = Ledger.load(files.ledger, key);
  final decision = decideToday(
    ledger,
    day: day,
    now: now,
    key: key,
    files: files,
  );
  block['credits_today'] = theoryCredits(ledger, day).today;
  block['needed'] = decision.needed;
  final tutor = TutorFiles(files.tutor, key);
  final state = gatherPhase(
    ledger: ledger,
    curriculum: curriculum,
    pool: ProblemPool.load(files.pool, key),
    tutor: tutor,
  );
  if (state == null) return;
  block['unit'] = state.unit;
  block['phase'] = state.phase.name;
  final minutes = payingPool(
    state,
    ledger,
    day: day,
    curriculum: curriculum,
    tutor: tutor,
    phaseFile: PhaseFile(files.phase, key),
  )?.total;
  block['minutes_today'] = minutes;
  if (minutes != null) {
    block['minutes_into_credit'] = minutesIntoCredit(
      ledger,
      state,
      minutes,
      day: day,
    );
  }
}
