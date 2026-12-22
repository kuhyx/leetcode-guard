/// The visitor's ledger in browser storage, served to the real status
/// controller as if it were the PC's snapshot.
library;

import 'dart:convert';

import 'package:leetcode_guard/site/rules.dart';
import 'package:leetcode_guard/site/sample.dart';
import 'package:leetcode_guard/site/snapshot.dart';
import 'package:leetcode_guard/src/data/snapshot_cache.dart';
import 'package:leetcode_guard/src/data/snapshot_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The preference the ledger is kept under.
const kLedgerKey = 'site_ledger';

/// Reads, changes and saves the ledger.
class SiteStore implements SnapshotSource {
  /// A store on [prefs].
  new(this.prefs, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now {
    ledger = _read() ?? sampleLedger(this.clock());
  }

  /// Browser storage.
  final SharedPreferences prefs;

  /// The visitor's clock.
  final DateTime Function() clock;

  /// The current record.
  late Ledger ledger;

  /// Today on the visitor's calendar.
  DateTime get today => dayOf(clock());

  Ledger? _read() {
    final body = prefs.getString(kLedgerKey);
    if (body == null) return null;
    try {
      return Ledger.fromJson(jsonDecode(body) as Map<String, Object?>);
    } on Object {
      // A damaged record must not leave a blank page.
      return null;
    }
  }

  Future<void> _save() async {
    await prefs.setString(kLedgerKey, jsonEncode(ledger.toJson()));
  }

  /// Logs a solve made today and takes the day's price if it is now covered.
  Future<void> log({
    required String title,
    required String level,
    required String lang,
  }) async {
    ledger.solves.add(
      LoggedSolve(day: dayKey(today), title: title, level: level, lang: lang),
    );
    ledger.settle(today);
    await _save();
  }

  /// Takes back a solve logged today.
  Future<void> remove(LoggedSolve solve) async {
    ledger.remove(solve, today);
    await _save();
  }

  /// Replaces everything with an empty record starting today.
  Future<void> startEmpty() async {
    ledger = Ledger(start: dayKey(today));
    await _save();
  }

  /// Puts the invented month back.
  Future<void> loadSample() async {
    ledger = sampleLedger(clock());
    await _save();
  }

  @override
  Future<String?> fetch() async {
    if (ledger.settle(today)) await _save();
    return jsonEncode(siteSnapshot(ledger, clock()));
  }

  @override
  Future<String?> heartbeat() async =>
      jsonEncode(clock().toUtc().toIso8601String());
}

/// The snapshot is rebuilt from the ledger, so nothing is cached.
class NoCache implements SnapshotCache {
  /// The cache that keeps nothing.
  const new();

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String body) async {}
}
