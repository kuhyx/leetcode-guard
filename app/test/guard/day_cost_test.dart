import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:test/test.dart';

import 'golden.dart';

void main() {
  test('every day costs what Python says (scripts/dart_parity.py)', () {
    final text = File('test/guard/golden/day_cost.json').readAsStringSync();
    final rows = (jsonDecode(text) as List).cast<List<dynamic>>();
    expect(rows, hasLength(300));
    var day = Day(2026, 8, 1);
    for (final row in rows) {
      expect([
        day.key,
        dayCost(day),
        dayCost(day, base: 3),
        pricingFor(day).penalisedCost(day),
        surchargeApplies(day),
      ], row);
      day = day.plus(1);
    }
  });

  test('the words and terms of a price are those of Python', () {
    final [sentences, terms] = golden('pricing_words').cast<List<dynamic>>();
    expect([
      for (var base = 0; base < 6; base++) Pricing.tiered(base).describe(),
    ], sentences);
    expect([
      for (var n = 0; n < 7; n++)
        [
          baseTerms(Day(2026, 12, 21).plus(n)).perBase,
          baseTerms(Day(2026, 12, 21).plus(n)).flat,
        ],
    ], terms);
  });

  test('a day reads back, and what is no day is null', () {
    expect(Day.parse('2026-12-24')?.key, '2026-12-24');
    for (final text in ['2026-06-31', '2026-13-01', 'today', '2026-1-2', '']) {
      expect(Day.parse(text), isNull, reason: text);
    }
  });

  test('the day is the local one', () {
    final late = DateTime(2026, 12, 24, 23, 59);
    expect(Day.local(late.toUtc()).key, '2026-12-24');
  });
}
