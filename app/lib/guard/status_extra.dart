/// What the status shows besides the gate: solves, escape budgets and the age
/// of the caches (`_status_extra.py`). It reads; it fetches and writes nothing.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';

/// One credited submission.
typedef Solve = ({String day, String slug, String lang, String id});

/// Everything in the ledger, counted.
class LedgerStats {
  /// The counts of [ledger] on [today]; the lists end after [limit].
  factory of(Ledger ledger, {required Day today, int limit = 15}) {
    final credits = ledger.ofKind(Kind.credit).toList();
    final charges = ledger.ofKind(Kind.charge).toList();
    final solves = _newestFirst([
      for (final entry in credits)
        (
          day: entry.day,
          slug: entry.detail['title_slug'] ?? '?',
          lang: entry.detail['lang'] ?? '',
          id: entry.id,
        ),
    ], (solve) => solve.day);
    final days = [for (final solve in solves) ?Day.parse(solve.day)];
    final weekAgo = today.plus(-7);
    final all = [for (final entry in ledger.entries.values) entry.day]..sort();
    return LedgerStats._(
      entries: ledger.entries.length,
      earned: credits.fold(0, (sum, entry) => sum + entry.amount),
      spent: charges.fold(0, (sum, entry) => sum + entry.amount),
      seen: ledger.ofKind(Kind.seen).length,
      bootstrapped: ledger.ofKind(Kind.bootstrap).isNotEmpty,
      solvesToday: days.where((day) => day == today).length,
      solvesThisWeek: days.where((day) => weekAgo < day).length,
      recentSolves: solves.take(limit).toList(),
      chargedDays: _newestFirst([
        for (final entry in charges) entry.day,
      ], (day) => day).take(limit).toList(),
      firstDay: all.firstOrNull,
    );
  }

  const new _({
    required this.entries,
    required this.earned,
    required this.spent,
    required this.seen,
    required this.bootstrapped,
    required this.solvesToday,
    required this.solvesThisWeek,
    required this.recentSolves,
    required this.chargedDays,
    required this.firstDay,
  });

  /// Sorted by [day] downwards; those of one day keep their order.
  static List<T> _newestFirst<T>(List<T> all, String Function(T) day) {
    final sorted = all.indexed.toList()
      ..sort((a, b) {
        final order = day(b.$2).compareTo(day(a.$2));
        return order != 0 ? order : a.$1.compareTo(b.$1);
      });
    return [for (final (_, one) in sorted) one];
  }

  /// All entries of any kind.
  final int entries;

  /// Credits given.
  final int earned;

  /// Credits the days took.
  final int spent;

  /// Submissions seen that gave no credit.
  final int seen;

  /// Whether the first run has marked the old submissions.
  final bool bootstrapped;

  /// Credited submissions today.
  final int solvesToday;

  /// Credited submissions in the last 7 days.
  final int solvesThisWeek;

  /// The newest credited submissions.
  final List<Solve> recentSolves;

  /// The newest days that were charged.
  final List<String> chargedDays;

  /// The day of the oldest entry.
  final String? firstDay;
}

/// How much of one way out is used.
class BudgetStatus {
  /// What [tracker] says on [today].
  new(EscapeTracker tracker, this.label, {required Day today})
    : policy = tracker.policy,
      week = tracker.count(7, today: today),
      month = tracker.count(30, today: today),
      quarter = tracker.count(90, today: today),
      exhausted = tracker.exhausted(today: today),
      nextWaitSeconds = tracker.waitSeconds(today: today);

  /// Its name for the reader.
  final String label;

  /// The limits.
  final EscapePolicy policy;

  /// Uses in 7 days.
  final int week;

  /// Uses in 30 days.
  final int month;

  /// Uses in 90 days.
  final int quarter;

  /// Whether a limit is reached.
  final bool exhausted;

  /// How long the next use would wait.
  final int nextWaitSeconds;

  /// All of it in one line.
  String get summary =>
      '$label: $week/${policy.perWeek} per 7d, '
      '$month/${policy.perMonth} per 30d, '
      '$quarter/${policy.perQuarter} per 90d';
}

/// How old one cache file is.
class CacheStatus {
  const new _(this.name, {this.exists = true, this.entries = 0, this.ageDays});

  /// Looks at the file [path] called [name], which has its rows under [rows].
  /// A broken file has no rows and no age.
  factory read(String path, String name, String rows, {required DateTime now}) {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      return CacheStatus._(name, exists: false);
    }
    try {
      if (jsonDecode(File(path).readAsStringSync()) case final Json raw) {
        final list = raw[rows];
        final fetched = raw['fetched_at'];
        return CacheStatus._(
          name,
          entries: list is List ? list.length : 0,
          ageDays: fetched is num
              ? max(0, (now.microsecondsSinceEpoch / 1e6 - fetched) / 86400)
              : null,
        );
      }
    } on Exception catch (error) {
      guardLog('cache $name at $path is unreadable: $error');
    }
    return CacheStatus._(name);
  }

  /// Its name for the reader.
  final String name;

  /// Whether there is a file.
  final bool exists;

  /// How many rows it has.
  final int entries;

  /// Its age; null when the file does not say.
  final double? ageDays;

  /// [days] with one decimal; as in Python an exact half goes to the even
  /// side, and only a quarter can be one.
  static String _tenths(double days) => (days * 4) % 2 == 1
      ? (double.parse(roundedEven(days * 10)) / 10).toStringAsFixed(1)
      : days.toStringAsFixed(1);

  /// [ageDays] as the summary shows it: the exact age changes every minute,
  /// and a pushed snapshot must stay the same while nothing happens.
  double? get roundedAgeDays => switch (ageDays) {
    final days? => double.parse(_tenths(days)),
    null => null,
  };

  /// All of it in one line.
  String get summary {
    if (!exists) return '$name: none';
    final days = ageDays;
    final age = days == null ? 'unknown age' : '${_tenths(days)} days old';
    return '$name: $entries entries, $age';
  }
}
