import 'package:leetcode_guard/guard/cli_args.dart';
import 'package:test/test.dart';

import 'golden.dart';

/// Runs [argv] as the Python `main` does, noting what would have run.
Future<Map<String, Object?>> _run(List<String> argv) async {
  final calls = <List<Object?>>[];
  var out = '';
  var err = '';
  int note(
    String name, [
    Map<String, Object?> named = const {},
    List<String>? by,
  ]) {
    calls.add([name, by ?? <String>[], named]);
    return 7;
  }

  int code;
  try {
    final args = parseCliArgs(argv);
    final run = chosenCommand(args, (
      probe: () => note('cmd_probe'),
      status: ({by, price, goals}) =>
          note('cmd_status', {'by': by, 'price': price, 'goals': goals}),
      check: () => note('cmd_check'),
      login: () => note('cmd_login'),
      sync: () => note('cmd_sync'),
      cacheStatements: () => note('cmd_cache_statements'),
      backfillDifficulty: ({required maxFetch}) =>
          note('cmd_backfill_difficulty', {'max_fetch': maxFetch}),
      pushSnapshot: () => note('cmd_push_snapshot'),
      flagged: ({required asJson}) => note('cmd_flagged', {'as_json': asJson}),
      repairReviewClear: () => note('cmd_repair_review_clear'),
      tomorrow: () => note('cmd_tomorrow'),
      postmortemDryRun: (unit) =>
          note('cmd_postmortem_dry_run', const {}, [unit]),
    ));
    code = run != null
        ? await run()
        : note('cmd_lock', {
            'demo_mode': !args.has('--production'),
            'evening': args.has('--evening'),
          });
  } on CliExit catch (stop) {
    out = stop.out;
    err = stop.err;
    code = stop.code;
  }
  return {'argv': argv, 'calls': calls, 'out': out, 'err': err, 'code': code};
}

void main() {
  test('every golden command line', () async {
    for (final row in golden('status2_args').cast<Map<String, dynamic>>()) {
      final argv = (row['argv'] as List).cast<String>();
      expect(await _run(argv), row, reason: '$argv');
    }
  });
}
