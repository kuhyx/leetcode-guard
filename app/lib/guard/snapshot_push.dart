/// Publishes the status snapshot to Firebase for the status app.
///
/// Everything is sealed: a device without the passphrase pushes nothing. A
/// push never affects the gate.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/coach_log.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/postmortem_progress.dart';
import 'package:leetcode_guard/guard/postmortem_view.dart';
import 'package:leetcode_guard/guard/profile_cache.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot.dart';
import 'package:leetcode_guard/guard/snapshot_files.dart';
import 'package:leetcode_guard/guard/snapshot_rtdb.dart';
import 'package:leetcode_guard/guard/status_full.dart';
import 'package:leetcode_guard/guard/status_timer.dart';

/// The snapshot's leaf.
final snapshotPath = '${snapshotLayout.prefix}/status';

/// The hash of what [snapshotPath] holds; the phone polls it.
final statusHashPath = '${snapshotLayout.prefix}/status_hash';

/// The time of the last push.
final heartbeatPath = '${snapshotLayout.prefix}/heartbeat';

/// Names the credential cache: not the ledger sync's, so that the two never
/// refresh one token file against each other.
const snapshotApp = 'leetcode_guard_status';

/// How long one request may take.
const pushTimeout = Duration(seconds: 10);

/// What one push did, in words the journal can carry.
typedef PushResult = ({bool pushed, String reason, int size});

/// Gives a signed-in, sealing store.
typedef Connect = Future<RemoteStore> Function();

/// The store the snapshot is written to, over [network].
///
/// Throws [ConfigException], [RemoteSyncError] or [E2eLockedError]; then
/// nothing may be written.
Future<RemoteStore> openSnapshotStore(
  GuardFiles files,
  http.Client network, {
  E2e? e2e,
  ClientFor? clientFor,
  Mint? mint,
}) async {
  final sessions = FirebaseSessions(files, TimedClient(network, pushTimeout));
  final client = await sessions.connect(
    snapshotApp,
    clientFor: clientFor,
    mint: mint,
  );
  final key = await (e2e ?? E2e(files)).unlockShared(client);
  final writer = silentStoreFor(
    client,
    databaseUrl: sessions.loadConfig().databaseUrl,
    timeout: pushTimeout,
  );
  return sealed(writer, key, snapshotLayout);
}

/// Reads every source and assembles the snapshot. Writes no ledger.
///
/// The one network call is the profile's, which its mirror rate-limits.
Future<Map<String, Object?>> gatherSnapshot(
  GuardFiles files, {
  required OrderPaths paths,
  required HmacKey? key,
  required Coach coach,
  required DateTime now,
  Asker Function()? open,
  Systemctl systemctl = runSystemctl,
  Which which = findProgram,
  Map<String, String>? environment,
}) async {
  final full = await gatherFull(
    files: files,
    paths: paths,
    key: key,
    now: now,
    systemctl: systemctl,
    which: which,
    environment: environment,
  );
  final profile = await refreshProfile(
    files,
    now: now.microsecondsSinceEpoch / Duration.microsecondsPerSecond,
    creditCount: full.gate.balance.credits,
    open: open,
  );
  final snapshot = buildSnapshot(
    full,
    // Read again: the refresh may just have rewritten the mirror.
    progress: readProgressCache(files.data('progress_cache.json')),
    profile: profile,
    coach: readCoach(files.coachSessions, coach),
    off: OffDays.read(files),
    now: now,
  );
  snapshot['postmortems'] = snapshotPostmortems(files.tutor);
  snapshot['postmortem_progress'] = _progressOrNull(files.tutor);
  return snapshot;
}

Json? _progressOrNull(String tutor) {
  try {
    return readProgress(tutor);
  } on Exception catch (error) {
    guardLog(
      'post-mortem progress failed, section unknown: ${error.runtimeType}',
    );
    return null;
  }
}

/// Whether this is the standby PC (system-maintenance `failover.py`) while the
/// other one runs the tutor. Its tutor files are old then, so publishing them
/// would put old card counts on the phone over the main PC's.
Future<bool> standsBy(GuardFiles files, Systemctl systemctl) async {
  final role = File('${files.home}/.config/failover/role');
  try {
    if (!role.existsSync()) return false;
    if (role.readAsStringSync().trim() != 'standby') return false;
  } on IOException catch (error) {
    guardLog('failover role unreadable, publishing: ${error.runtimeType}');
    return false;
  }
  final tutor = await systemctl(const ['is-active', 'tutor.service']);
  return tutor?.trim() != 'active';
}

/// Writes the heartbeat, and the snapshot plus its hash when the content
/// changed.
///
/// The local copy comes first, whatever the network does. A standby PC stops
/// there ([standsBy]). The hash follows
/// the snapshot, and a failed write leaves the heartbeat stale.
Future<PushResult> pushSnapshot(
  GuardFiles files,
  Json snapshot, {
  required Connect connect,
  Systemctl systemctl = runSystemctl,
}) async {
  writeLocalSnapshot(localSnapshotFile(files), snapshot);
  if (await standsBy(files, systemctl)) {
    return (pushed: true, reason: 'standby PC: not published', size: 0);
  }
  final digest = contentHash(snapshot);
  final state = pushStateFile(files);
  final changed = digest != readPushedHash(state, target: snapshotPath);
  final text = canonicalJson(snapshot);
  final beat = '${snapshot['generated_at']}';
  try {
    final store = await connect();
    if (changed) {
      await store.putFileText(
        snapshotPath,
        text,
        message: 'leetcode-guard: status',
      );
      await store.putFileText(
        statusHashPath,
        digest,
        message: 'leetcode-guard: hash',
      );
      writePushedHash(state, digest, target: snapshotPath);
    }
    await store.putFileText(
      heartbeatPath,
      beat,
      message: 'leetcode-guard: beat',
    );
  } on ConfigException catch (error) {
    return _failed(error.message);
  } on RemoteSyncError catch (error) {
    return _failed(error.message);
  } on E2eLockedError catch (error) {
    return _failed(error.message);
  } on IOException catch (error) {
    return _failed(error);
  }
  if (!changed) {
    return (
      pushed: true,
      reason: 'unchanged; heartbeat $beat',
      size: beat.length,
    );
  }
  return (
    pushed: true,
    reason: 'pushed ${text.length} bytes to $snapshotPath + hash + heartbeat',
    size: text.length + digest.length + beat.length,
  );
}

/// [why] is the message alone, as Python words the reason.
PushResult _failed(Object why) {
  guardLog('snapshot push failed: $why');
  return (pushed: false, reason: 'snapshot push failed: $why', size: 0);
}

/// [gather] and push, letting nothing escape: the harvest timer calls this.
Future<PushResult> pushQuietly(
  GuardFiles files, {
  required Future<Json> Function() gather,
  required Connect connect,
  Systemctl systemctl = runSystemctl,
}) async {
  try {
    return await pushSnapshot(
      files,
      await gather(),
      connect: connect,
      systemctl: systemctl,
    );
  } on Object catch (error, stack) {
    // The type only: a network error's text can hold the token.
    guardLog('snapshot push raised: ${error.runtimeType}\n$stack');
    return (pushed: false, reason: 'snapshot push raised', size: 0);
  }
}

/// `--push-snapshot`: one push, its outcome printed; 1 when it failed.
Future<int> cmdPushSnapshot(
  GuardFiles files, {
  required Future<Json> Function() gather,
  required Connect connect,
  required void Function(String text) out,
}) async {
  final result = await pushQuietly(files, gather: gather, connect: connect);
  out(result.reason);
  return result.pushed ? 0 : 1;
}
