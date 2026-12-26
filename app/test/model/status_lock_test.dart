import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';

import '../support/fixtures.dart';

void main() {
  test("parses the PC window's screen with its rows in order", () {
    final lock = fixture('snapshot_lock_solve').status!.lock!;
    expect(lock.unpaid, isTrue);
    final view = lock.view!;
    expect(view.screen.unit, 'Prefix sums');
    expect(view.screen.rework, ('arrays', 'prefix-sums'));
    expect(
      [for (final r in view.problems) r.difficulty],
      ['Easy', 'Medium', 'Hard'],
    );
  });

  test('an older snapshot has no lock', () {
    expect(fixture('snapshot_full').status!.lock, isNull);
  });

  test('malformed values read as unknown, never throw', () {
    final lock = LockData.fromJson({'unpaid': 'yes', 'view': 'nope'});
    expect(lock.unpaid, isNull);
    expect(lock.view, isNull);
  });

  test('a non-object lock is no lock', () {
    final s = StatusData.fromJson({'lock': 'unpaid'});
    expect(s.lock, isNull);
  });
}
