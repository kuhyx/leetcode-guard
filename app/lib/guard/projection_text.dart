/// The projection as lines of text, for `--status --by`
/// (`_projection_text.py`).
library;

import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/projection.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Said when there are no counts to show.
const unknownProgress =
    'Solved counts unknown -- LeetCode could not be reached and nothing is '
    'cached.';

// One decimal as Python writes it. toStringAsFixed differs on exact ties only,
// and a double is one only when it ends in .25 or .75.
String _oneDecimal(double value) {
  final quarters = value * 4;
  if (quarters % 2 != 1) return value.toStringAsFixed(1);
  return (double.parse(roundedEven(value * 10)) / 10).toStringAsFixed(1);
}

String _countLine(String label, int solved, int total) {
  final share = _oneDecimal(percent(solved, total)).padLeft(5);
  final left = total > solved ? total - solved : 0;
  return '${label.padRight(7)}${'$solved'.padLeft(5)} / '
      '${'$total'.padRight(5)} ($share %)${'$left'.padLeft(6)} left';
}

String _fetchedPhrase(double fetchedAt) {
  final stamp = DateTime.fromMicrosecondsSinceEpoch((fetchedAt * 1e6).round());
  return 'as of ${isoLocal(stamp).substring(0, 16).replaceFirst('T', ' ')}';
}

/// Where he stands now, per difficulty and overall.
List<String> progressLines(Progress? progress) {
  if (progress == null) return [unknownProgress];
  return [
    for (final name in difficulties)
      _countLine(name, progress.solved[name]!, progress.total[name]!),
    _countLine('All', progress.solvedAll, progress.totalAll),
    'LeetCode profile figures, ${_fetchedPhrase(progress.fetchedAt)}.',
  ];
}

String _rulesLine(Projection projection) {
  if (projection.debtLeftByRules == 0) {
    return 'The rules alone demand the same ${projection.rulesDemand} by then '
        '(debt fully repaid at 1 per Mon/Fri/Sat/Sun).';
  }
  return 'The rules alone would demand ${projection.rulesDemand} by then and '
      'leave ${projection.debtLeftByRules} of the debt still owed -- '
      'the figure above clears it too.';
}

const _assumption =
    'Assumes every new solve is a problem not solved before, served Easy '
    'first, then Medium, then Hard -- the suggestion order -- at 1, 2 and 4 '
    'credits each.';

/// The target, the working, and the position on that date.
List<String> projectionLines(Projection projection, Progress? progress) {
  final sick = projection.sickDays == 0 ? '' : ', ${projection.sickDays} sick';
  final span =
      'By ${formatTarget(projection.target)}, counting from '
      '${formatTarget(projection.firstDay)}: ${projection.gatedDays} gated '
      'day(s), ${projection.freeDays} free$sick.';
  final working =
      '${projection.baseCost} (day prices) + ${projection.debt} (debt) - '
      '${projection.available} (banked) = ${projection.required} credit(s) '
      'to earn.';
  final lines = [span, working, _rulesLine(projection)];
  final projected = projection.projected;
  if (projected == null || progress == null) {
    return lines
      ..add('Per-difficulty projection needs the solved counts above.');
  }
  return [
    ...lines,
    for (final name in difficulties)
      _countLine(name, projected[name]!, progress.total[name]!),
    _countLine(
      'All',
      difficulties.fold(0, (sum, name) => sum + projected[name]!),
      progress.totalAll,
    ),
    _assumption,
  ];
}
