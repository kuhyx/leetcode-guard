/// The ledger mirrored across devices.
///
/// One record per ledger entry, so a merge only adds rows. The backend holds
/// ciphertext only, and no failure here keeps the lock shut.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/commit_messages.dart';
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// The name of this app's Firebase session.
const syncAppName = 'leetcode_guard';

/// The prefix of the log; it is sealed under `<this>-e2e`.
const syncPathPrefix = 'leetcode-guard-sync/devices';

/// How long one request may be silent.
const syncTimeout = Duration(seconds: 15);

/// What one sync attempt did.
typedef SyncResult = ({
  bool pushed,
  int recordCount,
  int mergedIn,
  String reason,
});

SyncResult _off(String reason, {int records = 0}) =>
    (pushed: false, recordCount: records, mergedIn: 0, reason: reason);

/// What was pushed and read last, in the file Python uses.
class FileSyncState implements SyncStateStore {
  /// The state in [path].
  const new(this.path);

  /// The file.
  final String path;

  @override
  Future<SyncState> load() async {
    try {
      if (jsonDecode(readText(path)) case final Map<String, Object?> data) {
        final pushed = data['pushed_rev'];
        final peers = data['peer_revs'];
        return SyncState(
          pushedRev: pushed is String ? pushed : null,
          peerRevs: {
            if (peers is Map<String, Object?>)
              for (final MapEntry(:key, :value) in peers.entries)
                if (value is String) key: value,
          },
        );
      }
    } on FileSystemException {
      return const SyncState();
    } on FormatException {
      return const SyncState();
    }
    return const SyncState();
  }

  @override
  Future<void> save(SyncState state) async {
    File(path).parent.createSync(recursive: true);
    File('$path.tmp')
      ..writeAsStringSync(plainJson(state.toJson()))
      ..renameSync(path);
  }
}

String _uuid4(Random random) {
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// This PC's id in [path], made on first use.
String deviceIdentity(String path) {
  final file = File(path);
  final existing = file.existsSync() ? pythonStrip(readText(path)) : '';
  if (existing.isNotEmpty) return existing;
  final minted = _uuid4(Random.secure());
  file.parent.createSync(recursive: true);
  file.writeAsStringSync('$minted\n');
  return minted;
}

/// The ledger sync of one home folder.
class LedgerSync {
  /// Syncs [files] over [network], sealed by [e2e].
  new(this.files, http.Client network, {E2e? e2e})
    : client = TimedClient(network, syncTimeout),
      e2e = e2e ?? E2e(files);

  /// Whose files.
  final GuardFiles files;

  /// The network, with its time limit.
  final http.Client client;

  /// The sealing.
  final E2e e2e;

  /// The backend of this PC, or null when it has none: sync is off.
  ///
  /// Firebase when the shared config is there, else the GitHub mirror when
  /// there is a token. Without either the network is never reached.
  Future<RemoteStore?> ownStore({String? tokenPath}) async {
    final sessions = FirebaseSessions(files, client);
    if (FileSystemEntity.isFileSync(sessions.configPath)) {
      return await sessions.connect(syncAppName);
    }
    final token = readSyncToken(tokenPath ?? files.config('sync_token'));
    if (token == null) return null;
    return GitHubClient(
      owner: 'kuhyx',
      repo: 'syncs',
      token: token,
      httpClient: client,
    );
  }

  /// Pushes our rows and merges in those of other devices.
  ///
  /// A failure of the backend or a locked store is told in the result.
  Future<SyncResult> sync(
    String ledgerPath,
    HmacKey? key, {
    RemoteStore? remote,
    String? tokenPath,
  }) async {
    final ledger = Ledger.load(ledgerPath, key);
    if (!ledger.keyReadable) {
      // No row can be checked or signed: nothing may go out or come in.
      return _off('the HMAC key is unreadable -- not syncing');
    }
    final local = recordsFromLedger(pushable(ledger));
    final Log merged;
    try {
      final backend = remote ?? await ownStore(tokenPath: tokenPath);
      if (backend == null) {
        return _off(
          'no crdt-sync config and no sync token -- sync is disabled',
        );
      }
      final opened = await e2e.open(backend, syncPathPrefix);
      merged = await syncLog(
        client: opened.store,
        // One folder per PC, or each would write over the other's file.
        deviceId: deviceIdentity(files.data('.device_id')),
        pathPrefix: opened.layout.prefix,
        localLog: local,
        encode: encodeLog,
        decode: decodeLog,
        filename: 'ledger.json',
        commitMessage: kLedgerCommit,
        stateStore: FileSyncState(files.data('sync_state-e2e.json')),
        revsPath: opened.layout.revsPath,
      );
    } on GuardE2eLockedError catch (error) {
      guardLog('ledger sync skipped, e2e locked: $error');
      return _off('e2e locked, not syncing: $error', records: local.length);
    } on ConfigException catch (error) {
      return _failed(error.message, local.length);
    } on RemoteSyncError catch (error) {
      return _failed(error.message, local.length);
    }
    final added = take(ledger, entriesFromRecords(merged), key);
    if (added > 0) {
      ledger.save(ledgerPath);
      guardLog('merged $added ledger entries from other devices');
    }
    return (
      pushed: true,
      recordCount: merged.length,
      mergedIn: added,
      reason: 'pushed ${local.length} records, merged in $added',
    );
  }

  SyncResult _failed(String why, int records) {
    guardLog('ledger sync failed: $why');
    return _off('sync failed: $why', records: records);
  }

  /// [sync] for the lock's close path, where nothing may escape.
  Future<SyncResult> syncQuietly(
    String ledgerPath,
    HmacKey? key, {
    RemoteStore? remote,
    String? tokenPath,
  }) async {
    try {
      return await sync(ledgerPath, key, remote: remote, tokenPath: tokenPath);
    } on Object catch (error, stack) {
      guardLog('ledger sync raised: $error\n$stack');
      return _off('sync raised');
    }
  }
}
