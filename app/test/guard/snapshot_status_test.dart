import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/profile.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot.dart';
import 'package:leetcode_guard/guard/snapshot_projection.dart';
import 'package:leetcode_guard/guard/snapshot_status.dart';
import 'package:leetcode_guard/guard/status_full.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'status2_home.dart';

Future<FullStatus> _gather(GuardFiles home, Map<String, dynamic> row) {
  final [enabled, shown] = (row['timer'] as List).cast<String?>();
  return gatherFull(
    files: home,
    paths: pathsOf(home),
    key: row['signed'] as bool ? goldenKey : null,
    now: momentOf(row),
    systemctl: (arguments) async =>
        arguments.first == 'is-enabled' ? enabled : shown,
    which: (_) => '/bin/t',
    environment: const {},
  );
}

Profile? _profile(Object? raw) => switch (raw) {
  {
    'solved': final Map<String, dynamic> solved,
    'total': final Map<String, dynamic> total,
    'calendar': final Map<String, dynamic>? calendar,
    'acceptance_rate': final double? acceptance,
    'fetched_at': final double at,
  } =>
    Profile(
      solved: solved.cast(),
      total: total.cast(),
      calendar: calendar?.cast(),
      acceptanceRate: acceptance,
      fetchedAt: at,
    ),
  _ => null,
};

/// [text] with its times, which the golden's machine wrote in its own zone, in
/// the zone of this one.
String _here(String text) => text.replaceAllMapped(
  RegExp('"(generated_at|fetched_at)": "([^"]+)"'),
  (found) => '"${found[1]}": "${isoLocal(DateTime.parse(found[2]!))}"',
);

/// [document] without the lock's screen: newer than the Python goldens, and
/// covered by `view_wire_test.dart` and `snapshot_lock_test.dart`.
Map<String, Object?> _asPython(Map<String, Object?> document) {
  final status = document['status'] ?? document;
  ((status as Map)['lock'] as Map?)?.remove('view');
  return document;
}

void main() {
  test('the status block of a home is the one Python builds', () async {
    catchLog();
    for (final row in golden('status2_full').cast<Map<String, dynamic>>()) {
      final home = homeOf(row);
      final text = plainJson(
        _asPython(statusSection(await _gather(home, row))),
      );
      expect(text.replaceAll(home.home, '<home>'), row['text']);
    }
  });

  test('the whole snapshot of a home is the one Python builds', () async {
    catchLog();
    for (final row in golden('status2_whole').cast<Map<String, dynamic>>()) {
      final home = homeOf(row);
      final full = await _gather(home, row);
      final snapshot = buildSnapshot(
        full,
        progress: full.progress,
        profile: _profile(row['profile']),
        coach: row['coach'] as Map<String, dynamic>?,
        off: OffDays.read(home),
        now: momentOf(row),
      );
      expect(
        plainJson(_asPython(snapshot)).replaceAll(home.home, '<home>'),
        _here(row['text'] as String),
      );
    }
  });

  test('the targets are 90 days and 12 month ends', () {
    final targets = projectionTargets(Day(2027, 11, 30));
    expect(targets.map((day) => day.key), containsAll(['2028-02-29']));
    expect(targets.first.key, '2027-11-30');
    expect(targets.last.key, '2028-10-31');
    // Three of the month ends are among the 90 days.
    expect(targets, hasLength(99));
  });
}
