/// Which of the tutor's cards are due (`_review_due_rows.py`,
/// `_review_due.py`).
///
/// `review_due.json` has a signed row for each module with the due time of
/// every card in it. "Cannot check" is not "nothing due": one bad row or a
/// module without a row could be the one that hides the due cards.
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// The file's name in the tutor's folder.
const reviewDueFile = 'review_due.json';

/// A module's cards: when the row was written, in seconds since 1970, and when
/// each card is due, in milliseconds.
typedef DueCards = ({double at, List<int> times});

/// Each module's newest row in [rows]; of two from one moment, the one further
/// down. A row with a bad shape is left out.
Map<ModuleKey, DueCards> latestDue(Iterable<Row> rows) {
  final latest = <ModuleKey, DueCards>{};
  for (final row in rows) {
    if (row
        case {
          'kind': 'review_due',
          'detail': {
            'subject': final String subject,
            'module': final String module,
            'due_ms': final List<Object?> due,
            'at': final num at,
          },
        }
        when at.isFinite && due.every((time) => time is int)) {
      final key = (subject, module);
      if (at >= (latest[key]?.at ?? double.negativeInfinity)) {
        latest[key] = (at: at.toDouble(), times: due.cast<int>());
      }
    }
  }
  return latest;
}

/// What the file says of a unit's modules.
enum DueStatus {
  /// Cards are due.
  due,

  /// None is.
  clear,

  /// Cannot check; never to be taken for [clear].
  unknown,
}

/// One answer.
class DueRead {
  /// The [status]; [count] and [target] only with [DueStatus.due].
  const new(this.status, {this.count = 0, this.target, this.reason = ''});

  /// Whether cards are due.
  final DueStatus status;

  /// How many are due in [target].
  final int count;

  /// The first module of the unit with a card due.
  final ModuleKey? target;

  /// Why it cannot be checked, for the log.
  final String reason;
}

/// The answer for the modules [targets], in the unit's order, at [now] in
/// milliseconds since 1970, by the verified [rows].
DueRead decideDue(Iterable<Row> rows, List<ModuleKey> targets, int now) {
  final latest = latestDue(rows);
  for (final target in targets) {
    final times = latest[target]?.times ?? const [];
    final count = times.where((time) => time <= now).length;
    if (count > 0) {
      return DueRead(DueStatus.due, count: count, target: target);
    }
  }
  final unseen = targets.where((target) => !latest.containsKey(target));
  return unseen.isEmpty && targets.isNotEmpty
      ? const DueRead(DueStatus.clear)
      : DueRead(
          DueStatus.unknown,
          reason: 'no row for ${unseen.isEmpty ? 'any module' : unseen}',
        );
}

/// The reads of one lock run. It reads every few seconds, so a file that stays
/// unreadable is logged once and not each time.
class ReviewWatch {
  /// Reads from [tutor].
  new(this.tutor);

  /// The tutor's files.
  final TutorFiles tutor;

  bool _warned = false;

  /// The answer for [targets] at [now], in milliseconds since 1970.
  DueRead read(List<ModuleKey> targets, int now) {
    final reasons = <String>[];
    final rows = tutor.signedRows(
      reviewDueFile,
      strict: true,
      log: reasons.add,
    );
    final answer = rows == null
        ? DueRead(DueStatus.unknown, reason: reasons.join('; '))
        : decideDue(rows, targets, now);
    if (answer.status == DueStatus.unknown && !_warned) {
      _warned = true;
      guardLog(
        'due reviews cannot be checked for $targets: ${answer.reason}; '
        'showing the problems',
      );
    }
    return answer;
  }
}
