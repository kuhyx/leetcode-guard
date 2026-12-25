/// `--backfill-difficulty`: prices every credited problem, over as many calls
/// as it takes (`_cli_difficulty.py`).
///
/// Writes the signed difficulty rows only, never the ledger.
library;

import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/difficulty_resolve.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// What a run says: [credited] problems, what was done about them, and how
/// many are still [unknown].
List<String> backfillLines(int credited, Resolved result, int unknown) {
  final done =
      'difficulty $credited credited problems: ${result.already} already '
      'known, ${result.resolved} resolved now (${result.fetched} from '
      'LeetCode), ${result.failed} failed, ${result.deferred} deferred, '
      '${result.backedOff} backed off (unresolved < 24 h ago)';
  return [done, 'unknown    $unknown (counted as Easy until resolved)'];
}

/// Resolves the missing difficulties of every problem credited in [files],
/// says what is left through [say] and gives the exit code.
Future<int> cmdBackfillDifficulty({
  required GuardFiles files,
  required DateTime now,
  required int maxFetch,
  required void Function(String line) say,
  String keyPath = defaultKeyPath,
  Post? post,
}) async {
  final key = HmacKey.read(keyPath);
  final slugs = creditedSlugs(Ledger.load(files.ledger, key));
  final result = await resolveDifficulties(
    files,
    slugs,
    post: post ?? openLeetCode(files).post,
    now: now,
    key: key,
    maxFetch: maxFetch,
  );
  final known = trustedLevels(Ledger.load(files.difficulty, key));
  final unknown = slugs.where((slug) => !known.containsKey(slug)).length;
  backfillLines(slugs.length, result, unknown).forEach(say);
  return 0;
}
