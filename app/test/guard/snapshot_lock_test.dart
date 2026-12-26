import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_lock.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/view_wire.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'status2_home.dart';

void main() {
  test('the lock block of a home is the one Python builds', () async {
    catchLog();
    for (final row in golden('status2_lock').cast<Map<String, dynamic>>()) {
      final home = homeOf(row);
      final key = row['signed'] as bool ? goldenKey : null;
      final now = momentOf(row);
      final gate = await gatherStatus(
        files: home,
        paths: pathsOf(home),
        key: key,
        now: now,
      );
      final block = await gatherLock(
        gate.verdict,
        gate.unit.view,
        Ledger.load(home.ledger, key),
        files: home,
        paths: pathsOf(home),
        key: key,
        now: now,
        which: (_) => row['tutor'] as bool ? '/bin/t' : null,
        environment: const {},
      );
      expect(plainJson(block), row['lock']);

      // With the gate's decision the window's screen goes along.
      final sent = await gatherLock(
        gate.verdict,
        gate.unit.view,
        Ledger.load(home.ledger, key),
        files: home,
        paths: pathsOf(home),
        key: key,
        now: now,
        which: (_) => row['tutor'] as bool ? '/bin/t' : null,
        environment: const {},
        decision: gate.decision,
      );
      final view = viewFromJson(sent['view'])!;
      expect(
        [for (final line in view.problems) line.url],
        [
          for (final shown
              in (sent['rows']! as List).cast<Map<String, Object?>>())
            shown['url'] ?? shown['route'],
        ],
      );
    }
  });
}
