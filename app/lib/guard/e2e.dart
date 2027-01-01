/// The sealing of everything the guard puts in a sync backend (`_e2e.py`).
///
/// Locked fails closed: no passphrase, a wrong one or an unreadable header is
/// an error, and nothing is ever written in the clear.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crypto/crypto.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// The old tree of the snapshot leaves; it never existed.
const snapshotOldPrefix = 'leetcode-guard/snapshot';

/// Where the snapshot leaves are.
final snapshotLayout = E2eLayout.of(snapshotOldPrefix);

/// Where the phone's error reports are.
final appErrorsLayout = E2eLayout.of('leetcode-guard/app_errors');

final _hexKey = RegExp(r'^[0-9a-fA-F]{64}$');

/// No key can be had, so the caller skips the tick.
class GuardE2eLockedError implements Exception {
  /// Locked because of [message].
  const new(this.message);

  /// Why.
  final String message;

  @override
  String toString() => message;
}

/// An open store: the sealing view, its paths and the key behind it.
typedef OpenE2e = ({EncryptingStore store, E2eLayout layout, E2eKey key});

/// [inner] sealing every path under [layout]'s prefix.
EncryptingStore sealed(RemoteStore inner, E2eKey key, E2eLayout layout) =>
    EncryptingStore(
      inner,
      key,
      pathPrefix: layout.prefix,
      revsPath: layout.revsPath,
      e2ePath: layout.e2ePath,
    );

/// The passphrase, the derived keys and the copy memos of one home folder.
class E2e {
  /// Sealing for [files]; [params] is the cost of a header made here.
  const new(this.files, {this.params = Argon2Params.recommended});

  /// Whose files.
  final GuardFiles files;

  /// The Argon2 cost of a header this PC creates.
  final Argon2Params params;

  /// The passphrase all apps of crdt-sync share.
  String get passwordPath => '${files.home}/.config/crdt-sync/password';

  /// The folder of cached keys and copy memos.
  String get stateDir => files.data('e2e');

  /// The passphrase, or `''` (locked) when it cannot be read.
  String readPassphrase() {
    try {
      return pythonStrip(readText(passwordPath));
    } on FileSystemException catch (error) {
      guardLog('crdt-sync passphrase unreadable: ${error.message}');
      return '';
    }
  }

  /// Unlocks [store], copies [oldPrefix] when it changed, and returns the
  /// sealing view.
  ///
  /// Throws [GuardE2eLockedError] without a key, and [E2eHeaderError] when the
  /// header broke under a cached key.
  Future<OpenE2e> open(RemoteStore store, String oldPrefix) async {
    final layout = E2eLayout.of(oldPrefix);
    final slug = '${sha256.convert(utf8.encode(oldPrefix))}'.substring(0, 16);
    final base = '$stateDir/e2e-$slug';
    final key = await _unlock(store, layout, '$base.key');
    final fingerprint = await _fingerprint(store, oldPrefix);
    final memo = File('$base.copied');
    if (!memo.existsSync() || readText(memo.path) != fingerprint) {
      await copyToEncrypted(
        store: store,
        key: key,
        fromPrefix: oldPrefix,
        layout: layout,
      );
      Directory(stateDir).createSync(recursive: true);
      memo.writeAsStringSync(fingerprint);
    }
    return (store: sealed(store, key, layout), layout: layout, key: key);
  }

  /// The key behind `leetcode-guard/e2e`, creating the header on first use.
  Future<E2eKey> unlockShared(RemoteStore client) async =>
      (await open(client, snapshotOldPrefix)).key;

  Future<E2eKey> _unlock(
    RemoteStore store,
    E2eLayout layout,
    String keyPath,
  ) async {
    final cached = await _cachedKey(keyPath);
    if (cached != null) {
      final state = await openE2e(
        store: store,
        pathPrefix: layout.prefix,
        key: cached,
        e2ePath: layout.e2ePath,
        revsPath: layout.revsPath,
      );
      if (state is E2eReady) return cached;
      if (state case E2eLocked(reason: E2eLockReason.badHeader)) {
        throw E2eHeaderError('the header at ${layout.e2ePath} is unreadable');
      }
    }
    final passphrase = readPassphrase();
    if (passphrase.isEmpty) {
      throw const GuardE2eLockedError('no crdt-sync passphrase on this device');
    }
    final E2eKey key;
    try {
      key = await unlockE2e(
        store: store,
        pathPrefix: layout.prefix,
        passphrase: passphrase,
        params: params,
        e2ePath: layout.e2ePath,
      );
    } on E2eWrongPassphraseError catch (error) {
      throw GuardE2eLockedError('$error');
    } on E2eHeaderError catch (error) {
      throw GuardE2eLockedError('$error');
    }
    Directory(stateDir).createSync(recursive: true);
    writeAtomically(
      keyPath,
      key.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    );
    return key;
  }

  Future<E2eKey?> _cachedKey(String path) async {
    if (!File(path).existsSync()) return null;
    final String text;
    try {
      text = pythonStrip(readText(path));
    } on FormatException {
      return null;
    }
    if (!_hexKey.hasMatch(text)) return null;
    return await E2eKey.fromBytes([
      for (var at = 0; at < 64; at += 2)
        int.parse(text.substring(at, at + 2), radix: 16),
    ]);
  }

  Future<String> _fingerprint(RemoteStore store, String oldPrefix) async {
    if (store is! BulkMapReader) return '';
    final revs = await (store as BulkMapReader).getStringMap(
      defaultRevsPath(oldPrefix),
    );
    final keys = revs.keys.toList()..sort();
    return [for (final key in keys) '$key=${revs[key]}'].join(';');
  }
}
