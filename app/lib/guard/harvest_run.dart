/// Credits solves made while no lock window is up: the one-minute harvest
/// (`_harvest_run.py`).
///
/// It never holds the instance lock, never writes while a lock is up, never
/// seeds, and settles only in a run that minted a credit.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/debt.dart';
import 'package:leetcode_guard/guard/deferral.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/difficulty_resolve.dart';
import 'package:leetcode_guard/guard/display_lines.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate_progress.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/harvest.dart';
import 'package:leetcode_guard/guard/instance.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';
import 'package:leetcode_guard/guard/theory_poll.dart';

/// What a harvest says when the gate is on screen.
const lockIsUpLine = 'a lock is up; its own poll loop harvests';

/// Whether a lock run holds the instance lock at [path], without keeping it.
///
/// A lock file that cannot be opened counts as held: the lock may own the
/// ledger, and what is written then could be erased.
bool lockIsUp(String path) {
  try {
    final lock = FileLock.tryTake(path, mode: 420);
    if (lock == null) {
      guardLog('a lock run holds $path');
      return true;
    }
    lock.release();
    return false;
  } on FileSystemException catch (error) {
    guardLog('cannot open $path, assuming a lock is up: $error');
    return true;
  }
}

/// One harvest over [files], under the harvest lock: the line to print.
Future<String> runHarvest(
  GuardFiles files, {
  required OrderPaths paths,
  required HmacKey? key,
  required DateTime Function() clock,
  Asker Function(GuardFiles) open = openLeetCode,
  String nightStamp = nightLockdownStamp,
}) async {
  final now = clock();
  final day = Day.local(now);
  if (day < gateStart) {
    return 'gate not active until ${gateStart.key}; nothing to do';
  }
  final held = takeInstance(files.data('harvest.lock'));
  if (held == null) return 'another harvest is running';
  try {
    return await _Run(files, paths, key, day, now).once(open, nightStamp);
  } finally {
    held.release();
  }
}

/// The harvest proper, at one moment.
class _Run {
  new(this.files, this.paths, this.key, this.day, this.now);

  final GuardFiles files;
  final OrderPaths paths;
  final HmacKey? key;
  final Day day;
  final DateTime now;

  Future<String> once(
    Asker Function(GuardFiles) open,
    String nightStamp,
  ) async {
    final instance = files.data('instance.lock');
    if (lockIsUp(instance)) return lockIsUpLine;
    final client = open(files);
    final probe = await fetchRecentAc(client.post, client.username);
    // Look again after the round trip: a lock armed meanwhile has read the
    // ledger and will save over what is written now.
    if (lockIsUp(instance)) return lockIsUpLine;
    final ledger = Ledger.load(files.ledger, key);
    if (needsSeeding(ledger)) {
      return "ledger not seeded yet; the lock's first run seeds it";
    }
    // Theory minutes are a source of their own: a LeetCode outage must not
    // hold them back.
    var minted = _theory(ledger);
    var line = await _solves(ledger, probe, client.post);
    if (line.startsWith('credited')) {
      // A solve can finish the unit: decide the phase again in this run.
      minted += _theory(ledger);
    } else if (minted == 0) {
      return line;
    }
    if (minted > 0) line += '; theory credited $minted';
    final decision = decideToday(
      ledger,
      day: day,
      now: now,
      key: key,
      files: files,
    );
    final settled =
        !decision.state.locked && decision.apply(ledger, files.ledger);
    // After the credit and any charge are saved: a failure costs only the row.
    if (!await _deferred(nightStamp)) {
      applyProgress(
        ledger,
        decision,
        files.ledger,
        now: now,
        files: files,
        key: key,
      );
    }
    return settled ? '$line; settled today' : line;
  }

  /// Whether the morning session or tonight's lockdown stands the gate down:
  /// no part of a day the gate is not holding gets signed.
  Future<bool> _deferred(String nightStamp) async =>
      await deferForMorning(
            files.wakeAlarm('morning_session.json'),
            key: key,
            clock: () => now,
          ) !=
          null ||
      deferForNight(now, path: nightStamp) != null;

  int _theory(Ledger ledger) => pollTheory(
    ledger,
    files: files,
    key: key,
    curriculum: Curriculum.load(paths.delayed.curriculum),
    day: day,
    now: now,
  ).minted.length;

  Future<String> _solves(Ledger ledger, SolveProbe probe, Post post) async {
    if (!probe.usable) return 'could not check: ${probe.reason}';
    final result = harvest(
      ledger,
      probe,
      day: day,
      make: EntryMaker(now: now, key: key),
    );
    // Price before deciding: fresh credits first, then any credited problem
    // still lacking a signed difficulty row.
    await resolveDifficulties(
      files,
      [
        for (final entry in result.newCredits) '${entry.detail['title_slug']}',
        ...creditedSlugs(ledger),
      ],
      post: post,
      now: now,
      key: key,
    );
    if (result.gained == 0) {
      return 'nothing new (${result.alreadyKnown} known)';
    }
    commitHarvest(ledger, result, files.ledger);
    return 'credited ${result.gained}';
  }
}

/// The timer's run: the harvest's line, then the five display ones; exit 0.
///
/// The display lines come after the harvest lock is released, whatever it
/// found. A harvest that throws is logged and exits 1 with nothing printed.
Future<int> harvestMain({
  required Future<String> Function() harvest,
  required List<DisplayLine> lines,
  required void Function(String text) out,
}) async {
  try {
    out(await harvest());
  } on Object catch (error, stack) {
    guardLog('harvest failed: $error\n$stack');
    return 1;
  }
  for (final (:label, :write) in lines) {
    out('$label: ${await write()}');
  }
  return 0;
}
