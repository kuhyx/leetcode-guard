import 'dart:io';

import 'package:leetcode_guard/guard/lock_turn.dart';
import 'package:test/test.dart';

/// kuhy fixed the order of every lock on 2026-11-21. Each repo keeps its rank
/// as its own number, so this stops this repo drifting out of the order.
void main() {
  final row = RegExp(r'^\| \d+ \| [^|]+ \| (\w+) \| (\d+) \| [^|]+ \|$');
  final ranks = {
    for (final line in File('../DOCS-lock-order.md').readAsLinesSync())
      if (row.firstMatch(line) case final match?)
        match[1]!: int.parse(match[2]!),
  };

  test('the rank is the one in the table', () {
    expect(ranks['leetcode_guard'], rankLeetcodeGuard);
  });

  test('the table goes from the strongest lock down, with no tie', () {
    final listed = [...ranks.values];
    expect(listed, [...listed.toSet()]..sort((a, b) => b.compareTo(a)));
    expect(listed.length, greaterThan(5));
  });
}
