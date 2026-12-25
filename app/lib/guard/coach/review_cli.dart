/// The commands `/leetcode review` and the skeleton sheets run
/// (`leetcode_coach/review_cli.py`, DOCS-review.md).
///
/// A Claude Code session has no exported session log, so these commands are
/// its explicit write path. `review-finish` is the only writer of a `review`
/// event and of the review ledger. It signs the ledger row first and logs the
/// event second: a failure at either step leaves the slug flagged, so the
/// same command can run again.
///
/// `skeleton-open` puts the sheet on stdout byte for byte and nothing else
/// there: the stop gate passes a sheet only when the reply quotes it.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/coach/command_line.dart';
import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/flagged.dart';
import 'package:leetcode_guard/guard/coach/problem_history.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/review_ledger.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/ledger.dart';

part 'review_cli_usage.dart';

/// The causes a review can end with.
const reviewCauses = [
  'statement',
  'missing-idea',
  'idea-to-code',
  'debugging',
  'interruption',
];

const _moduleCause = 'missing-idea';
const _cardCauses = {'missing-idea', 'idea-to-code'};
const _nothing = 'nothing to review';
const _ok = 0;
const _refused = 1;
const _unchecked = 2;
const _notWritten = 3;
final _unit = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

/// What the three commands work on.
class ReviewCli {
  /// The commands over these files, printing to [out] and [err]; the bytes
  /// of a sheet go to [sheetOut].
  const new({
    required this.report,
    required this.ledger,
    required this.logs,
    required this.skeletons,
    required this.out,
    required this.err,
    required this.sheetOut,
  });

  /// The guard's report of flagged solves.
  final PrintReport report;

  /// The coach's signed ledger.
  final ReviewLedger ledger;

  /// The session files.
  final SessionLogs logs;

  /// The folder of the sheets `DOCS-<unit>.md`.
  final String skeletons;

  /// Stdout.
  final StringSink out;

  /// Stderr.
  final StringSink err;

  /// Stdout, for the bytes of a sheet.
  final void Function(List<int> bytes) sheetOut;

  /// Runs the command in [argv]; 0 only when it did its job.
  int main(List<String> argv) {
    final String command;
    final Map<String, String> args;
    try {
      (command, args) = _parse(argv);
    } on CommandExit catch (end) {
      return end.report(out, err);
    }
    return switch (command) {
      'review-list' => _list(),
      'review-finish' => _finish(
        args['slug']!,
        args['--cause']!,
        args['--module'],
      ),
      _ => _open(args['slug']!, args['unit']!),
    };
  }

  int _refuse(String why) {
    out.writeln('refused: $why');
    return _refused;
  }

  int _cannotCheck(CouldNotCheck error, [String tail = '']) {
    out.writeln('could not check: $error$tail');
    return _unchecked;
  }

  int _list() {
    final List<String> lines;
    try {
      lines = [for (final row in flaggedRows(report)) evidenceLine(row)];
    } on CouldNotCheck catch (error) {
      guardLog('review-list could not read the flagged report: $error');
      return _cannotCheck(error);
    }
    (lines.isEmpty ? const [_nothing] : lines).forEach(out.writeln);
    return _ok;
  }

  int _finish(String problem, String cause, String? module) {
    if ((cause == _moduleCause) != (module != null)) {
      return _refuse(
        '--module names the unit for --cause $_moduleCause and goes with '
        'no other cause; nothing written',
      );
    }
    if (module != null && !_unit.hasMatch(module)) {
      return _refuse('${pythonRepr(module)} is not a unit id; nothing written');
    }
    final String slug;
    final Set<String> reviewable;
    try {
      slug = slugFrom(problem);
      reviewable = flaggedSlugs(report);
    } on FormatException catch (error) {
      guardLog('review-finish got a bad problem name: ${error.message}');
      return _refuse('${error.message}; nothing written');
    } on CouldNotCheck catch (error) {
      guardLog('review-finish could not read the flagged report: $error');
      return _cannotCheck(error, '; nothing written');
    }
    if (!reviewable.contains(slug)) {
      return _refuse('$slug is not flagged, $_nothing; nothing written');
    }
    return _record(slug, cause, module, due: reviewable.length);
  }

  /// Writes the rows, then the event, and says which of the two happened.
  int _record(String slug, String cause, String? module, {required int due}) {
    final bool fresh;
    try {
      fresh = ledger.record(slug, cause, due: due, now: logs.clock());
    } on LedgerError catch (error) {
      guardLog('review of $slug not recorded: $error');
      out.writeln(
        'nothing written: no signed ledger row ($error), so no review event '
        'either; fix that and run the same command again',
      );
      return _notWritten;
    }
    try {
      logs.append(logs.path(slug), 'review', {
        'cause': cause,
        'module': ?module,
      });
    } on FileSystemException catch (error) {
      guardLog('review event for $slug not logged: $error');
      out.writeln(
        'ledger row written, review event NOT logged ($error); '
        'run the same command again',
      );
      return _notWritten;
    }
    final named = module == null ? '' : ', module $module';
    out
      ..writeln('review logged: $slug, cause $cause$named')
      ..writeln(
        'ledger row: '
        '${fresh ? 'written' : 'already there, not written twice'}',
      )
      ..writeln(
        _cardCauses.contains(cause)
            ? 'card: build ONE property -> operation card now '
                  '(DOCS-review.md step 6)'
            : 'card: none for this cause',
      );
    return _ok;
  }

  /// Logs a `skeleton` event and prints the sheet, after a code attempt: a
  /// `code` event, or a solve flagged now (the accepted answer is the code).
  int _open(String problem, String unit) {
    final String slug;
    try {
      slug = slugFrom(problem);
    } on FormatException catch (error) {
      guardLog('skeleton-open got a bad problem name: ${error.message}');
      return _refuse('${error.message}; nothing logged');
    }
    if (!_unit.hasMatch(unit)) {
      return _refuse('${pythonRepr(unit)} is not a unit id; nothing logged');
    }
    final sheet = '$skeletons/DOCS-$unit.md';
    if (!FileSystemEntity.isFileSync(sheet)) {
      return _refuse(
        'no skeleton sheet for unit ${pythonRepr(unit)} at $sheet; '
        'nothing logged',
      );
    }
    if (countEvents(logs.folder, slug, 'code') == 0) {
      final bool inReview;
      try {
        inReview = flaggedSlugs(report).contains(slug);
      } on CouldNotCheck catch (error) {
        guardLog('skeleton-open could not read the flagged report: $error');
        return _cannotCheck(
          error,
          '; no code attempt in the log, nothing logged',
        );
      }
      if (!inReview) {
        return _refuse(
          '$slug has no code attempt yet (no code event, not flagged): '
          'a skeleton opens only after the first code; nothing logged',
        );
      }
    }
    final bytes = File(sheet).readAsBytesSync();
    logs.append(logs.path(slug), 'skeleton', {'unit': unit});
    sheetOut(bytes);
    err.writeln('skeleton logged: $slug, unit $unit');
    return _ok;
  }
}
