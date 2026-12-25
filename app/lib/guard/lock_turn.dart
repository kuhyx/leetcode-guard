/// Which locker may hold the screen, and waiting with no window until it is
/// ours (`_arbiter.py`, `_queue.py`).
///
/// Every app publishes a claim before it builds a window. The guard never
/// gives up its turn for good: it arms after the lockers above it, or at the
/// latest at the deadline, so that no wait leaves the machine unlocked.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:leetcode_guard/guard/agent_proof.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_claims.dart';
import 'package:leetcode_guard/guard/safe_file.dart';

/// The guard is the last of the lockers (`_constants.py`).
const rankLeetcodeGuard = 125;

/// Publishes this app's claim and holds the screen for it.
class Arbiter {
  /// An arbiter for [app]; its files are in [runtimeDir].
  new(
    String app,
    int rank, {
    required String grab,
    required bool disableVt,
    String? runtimeDir,
    DateTime Function() now = DateTime.now,
    AgentProof? proof,
  }) : runtimeDir = runtimeDir ?? defaultRuntimeDir(),
       proof = proof ?? AgentProof(),
       _claim = Claim(
         app: app,
         rank: rank,
         pid: pid,
         started: utcIso(now()),
         grab: grab,
         disableVt: disableVt,
         instanceId: _newId(),
       );

  /// The folder shared with the other lockers.
  final String runtimeDir;

  /// What tells real agent releases from others.
  final AgentProof proof;

  /// This app's own claim.
  Claim get claim => _claim;

  Claim _claim;
  FileLock? _claimLock;
  FileLock? _holderLock;

  /// The file of this app's claim.
  String get claimPath =>
      '$runtimeDir/$claimsFolder/${'${claim.rank}'.padLeft(4, '0')}-'
      '${claim.pid}-${claim.instanceId}.json';

  /// Writes and locks the claim, so that others see this app.
  ///
  /// Throws a [FileSystemException] when the folder cannot be written.
  void publish() {
    _claimLock = _takeAndWrite(claimPath);
    if (_claimLock == null) {
      guardLog('could not lock own claim $claimPath; continuing unpublished');
    }
  }

  /// Every claim whose owner lives; removes the others.
  List<Claim> live() => liveClaims('$runtimeDir/$claimsFolder');

  /// Takes the holder lock: this app owns the screen. False when another has
  /// it.
  bool acquireHolder() {
    _holderLock ??= _takeAndWrite('$runtimeDir/holder.lock');
    return _holderLock != null;
  }

  /// Drops the holder lock only: the lower lockers go on waiting for us.
  void dropHolder() {
    _holderLock?.release();
    _holderLock = null;
  }

  /// Says whether the screen is really held now. Never throws.
  void setGrabHeld({required bool held}) {
    if (_claim.grabHeld == held) return;
    _claim = _claim.withGrab(held: held);
    for (final lock in [?_claimLock, ?_holderLock]) {
      _rewrite(lock, _claim.toJson());
    }
  }

  /// Drops the holder lock and the claim. Call it on every clean way out, or
  /// the next locker waits for an app that has finished.
  void release() {
    dropHolder();
    _claimLock?.release();
    _claimLock = null;
    try {
      File(claimPath).deleteSync();
    } on FileSystemException {
      // Never published, or removed already.
    }
  }

  /// Locks [path] and only then writes the claim in place: a loser must not
  /// empty the holder's file, and a new file would not carry the lock.
  FileLock? _takeAndWrite(String path) {
    final lock = FileLock.tryTake(path, mode: sharedMode);
    if (lock != null) File(lock.heldFile).writeAsStringSync(claim.toJson());
    return lock;
  }

  /// One write over the old text, with spaces up to its length: a reader never
  /// finds an empty or a half claim, which would hide this app.
  void _rewrite(FileLock lock, String text) {
    try {
      final file = File(lock.heldFile).openSync(mode: FileMode.append);
      try {
        final padded = text.padRight(file.lengthSync());
        file
          ..setPositionSync(0)
          ..writeFromSync(utf8.encode(padded));
      } finally {
        file.closeSync();
      }
    } on FileSystemException catch (error) {
      guardLog('could not rewrite claim file in place: $error');
    }
  }
}

/// 32 hex digits of a random UUID.
String _newId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 0x0F | 0x40;
  bytes[8] = bytes[8] & 0x3F | 0x80;
  return [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
}

/// The live claims that outrank ours, by rank alone: whoever is higher has the
/// screen now, however hard it grabs.
List<Claim> strongerClaims(Arbiter arbiter) => [
  for (final other in arbiter.proof.honoured(arbiter.live()))
    if (other.instanceId != arbiter.claim.instanceId &&
        other.rank > arbiter.claim.rank)
      other,
];

final _running = Stopwatch()..start();

/// How long this process has run; it only goes forward.
Duration elapsedSoFar() => _running.elapsed;

/// The clock and the sleep of a wait.
class Timebase {
  /// The real ones; tests pass their own.
  const new({this.sleep = Future<void>.delayed, this.now = elapsedSoFar});

  /// Waits.
  final Future<void> Function(Duration) sleep;

  /// A clock that only goes forward.
  final Duration Function() now;
}

/// The times of a wait.
class QueueTiming {
  /// Python's values.
  const new({
    this.grace = const Duration(milliseconds: 1500),
    this.poll = const Duration(seconds: 2),
    this.deadline = const Duration(hours: 6),
    this.heartbeat = const Duration(minutes: 5),
  });

  /// The wait before the first look, so that lockers that start together see
  /// each other's claims.
  final Duration grace;

  /// The pause between two looks.
  final Duration poll;

  /// After this long the guard arms anyway.
  final Duration deadline;

  /// How often a wait that goes on is said again.
  final Duration heartbeat;
}

/// How the wait ended.
class QueueResult {
  /// A wait of [waited] behind [blockedBy].
  const new(this.waited, this.blockedBy, {required this.timedOut});

  /// How long it took.
  final Duration waited;

  /// The apps waited for, in the order they were first seen.
  final List<String> blockedBy;

  /// Whether the deadline was hit.
  final bool timedOut;
}

/// [time] in whole seconds, as the log says it.
String secondsText(Duration time) =>
    roundedEven(time.inMicroseconds / Duration.microsecondsPerSecond);

/// Waits, showing nothing, until no higher locker lives. [arbiter] must have
/// published already, so that the lower ones wait for us in turn.
Future<QueueResult> waitForTurn(
  Arbiter arbiter, {
  QueueTiming timing = const QueueTiming(),
  Timebase timebase = const Timebase(),
}) async {
  final app = arbiter.claim.app;
  final started = timebase.now();
  var nextHeartbeat = timing.heartbeat;
  final seen = <String>[];
  if (timing.grace > Duration.zero) await timebase.sleep(timing.grace);
  while (true) {
    final blockers = strongerClaims(arbiter);
    final elapsed = timebase.now() - started;
    if (blockers.isEmpty) {
      if (seen.isNotEmpty) {
        guardLog(
          '$app waited ${secondsText(elapsed)}s behind ${seen.join(', ')}; '
          'arming now',
        );
      }
      return QueueResult(elapsed, seen, timedOut: false);
    }
    for (final blocker in blockers) {
      if (seen.contains(blocker.app)) continue;
      seen.add(blocker.app);
      guardLog(
        '$app is queued behind ${blocker.app} (rank ${blocker.rank}) -- '
        'waiting with no window',
      );
    }
    if (elapsed >= nextHeartbeat) {
      guardLog(
        '$app has been queued behind ${seen.join(', ')} for '
        '${secondsText(elapsed)}s with no window -- still waiting '
        '(deadline ${secondsText(timing.deadline)}s)',
      );
      while (nextHeartbeat <= elapsed) {
        nextHeartbeat += timing.heartbeat;
      }
    }
    if (elapsed >= timing.deadline) {
      guardLog(
        '$app waited ${secondsText(elapsed)}s behind ${seen.join(', ')} and '
        'gave up waiting -- arming anyway rather than leaving the machine '
        'unlocked',
      );
      return QueueResult(elapsed, seen, timedOut: true);
    }
    await timebase.sleep(timing.poll);
  }
}
