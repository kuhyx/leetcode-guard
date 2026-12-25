/// The current unit for the read-only views (`_status_unit.py`). "Cannot
/// check" is never zero. Display only: nothing that pays may import it.
library;

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/theory_poll.dart';
import 'package:leetcode_guard/guard/theory_pool.dart';
import 'package:leetcode_guard/guard/unit_view.dart';
import 'package:leetcode_guard/guard/view_phase.dart';

/// The lock's unit view and the theory credits of the ledger.
class UnitStatus {
  /// What the views show.
  const new({
    required this.view,
    required this.creditsToday,
    required this.creditsTotal,
  });

  /// The unit view.
  final UnitView view;

  /// Trusted theory credits dated today.
  final int creditsToday;

  /// What every trusted theory credit is worth.
  final int creditsTotal;

  /// `theory` or `problems`: the lock's first action.
  String get leadsWith => view.phase == Phase.theory ? 'theory' : 'problems';
}

/// Reads the unit for [day]; [ledger] is the caller's loaded one.
UnitStatus gatherUnit(
  Ledger ledger, {
  required GuardFiles files,
  required HmacKey? key,
  required Curriculum? curriculum,
  required Day day,
}) {
  final credits = theoryCredits(ledger, day);
  return UnitStatus(
    view: UnitView.read(
      files: files,
      key: key,
      curriculum: curriculum,
      day: day,
    ),
    creditsToday: credits.today,
    creditsTotal: credits.total,
  );
}

/// Plain data for the snapshot and the MCP; null is unknown.
Map<String, Object?> unitMap(UnitStatus status) {
  final view = status.view;
  final live = view.source == UnitSource.live;
  final target = view.learnTarget;
  return {
    'unit': view.unit,
    'phase': view.phase.name,
    'source': view.source.name,
    'leads_with': status.leadsWith,
    'solved': live ? view.solved : null,
    'total': live ? view.total : null,
    'theory_minutes_today': view.minutesToday,
    'minutes_per_credit': minutesPerCredit,
    'theory_credits_today': status.creditsToday,
    'cards_taught': view.cardsTaught,
    'cards_total': view.cardsTotal,
    'cards_unreviewed': view.cardsUnreviewed,
    'cards_flagged': view.cardsFlagged,
    'lessons_ready': view.lessonsReady,
    'learn_target': target == null ? null : [target.$1, target.$2],
    'learn_route': learnRoute(view),
  };
}

/// The `--status` lines.
List<String> unitLines(UnitStatus status) {
  final view = status.view;
  final String head;
  if (view.source == UnitSource.unknown) {
    head = 'unit       unknown -- could not check, and no signed phase to hold';
  } else if (view.phase == Phase.none) {
    head = 'unit       none -- every unit is finished';
  } else {
    final start = 'unit       ${view.unit} -- ${view.phase.name}';
    head = view.source == UnitSource.held
        ? '$start (held: could not check), unknown Easy solved'
        : '$start, ${view.solved} / ${view.total} Easy solved';
  }
  final theory =
      'theory     ${view.minutesToday ?? 'unknown'} min today, '
      '$minutesPerCredit min = 1 credit, '
      '${status.creditsToday} credits minted today';
  final route = learnRoute(view);
  return [head, theory, if (route != null) 'learn      tutor --route $route'];
}

/// Why the lock leads with theory or with problems; an agent reads it.
String leadReason(UnitStatus status) {
  final view = status.view;
  final isHeld = view.source == UnitSource.held;
  final held = isHeld
      ? 'could not check the inputs, so this holds the last signed phase: '
      : '';
  if (view.source == UnitSource.unknown) {
    return 'could not check the inputs and no signed phase is readable: the '
        "lock shows today's problem list as before stage 4";
  }
  if (view.phase == Phase.none) {
    return "every unit is finished: the lock shows today's problem list";
  }
  if (view.phase == Phase.theory) {
    return '${held}unit ${view.unit}: its theory is not done, so the lock '
        'leads with the tutor (${learnRoute(view) ?? 'None'}); teaching '
        'minutes on it pay 1 credit per $minutesPerCredit, and its problems '
        'are listed below and still pay';
  }
  final left = isHeld
      ? 'unknown'
      : '${view.total - view.solved} of ${view.total}';
  return '${held}unit ${view.unit}: its theory is done and $left Easy problems '
      'are unsolved, so the lock leads with them; no theory is offered or paid '
      'until they are solved';
}
