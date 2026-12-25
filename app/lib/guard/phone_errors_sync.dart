/// The harvester's phone-error step: reads `app_errors` and notifies once per
/// error (`_phone_errors_sync.py`).
///
/// Nothing here can affect the gate: every expected failure is a line.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/e2e.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phone_errors.dart';
import 'package:leetcode_guard/guard/push_trigger.dart';
import 'package:leetcode_guard/guard/snapshot_push.dart';

/// The app's name and a warning mark; the body is the phone's own report.
const phoneErrorTitle = 'LeetGuard  ⚠';

/// How long `notify-send` may take.
const notifyTimeout = Duration(seconds: 5);

/// Shows one notification; false when it could not.
typedef Notify = Future<bool> Function(String title, String body);

/// `device -> report text`, opened, over [network].
///
/// Signs in as the snapshot push does, so there is no second session. Throws
/// [ConfigException], [RemoteSyncError] or [E2eLockedError]; then nothing is
/// read.
Future<Map<String, String>> fetchPhoneErrors(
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
  return await sealed(
    client,
    key,
    appErrorsLayout,
  ).getStringMap(appErrorsLayout.prefix);
}

/// Shows a desktop notification via `notify-send`; false (logged) on failure.
Future<bool> sendNotification(
  String title,
  String body, {
  Which which = findProgram,
  Duration timeout = notifyTimeout,
}) async {
  final binary = which('notify-send');
  if (binary == null) {
    guardLog('notify-send not found; no desktop notification: $body');
    return false;
  }
  final int code;
  final String said;
  try {
    final process = await Process.start(binary, [
      '--app-name=leetcode-guard',
      title,
      body,
    ]);
    final errors = StringBuffer();
    final read = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(errors.write);
    final drain = process.stdout.listen((_) {});
    try {
      (code, _, _) = await (
        process.exitCode,
        read.asFuture<void>(),
        drain.asFuture<void>(),
      ).wait.timeout(timeout);
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      // A child of its own may still hold the pipes.
      await read.cancel();
      await drain.cancel();
      rethrow;
    }
    said = errors.toString().trim();
  } on Exception catch (error) {
    guardLog('desktop notification failed ($error): $body');
    return false;
  }
  if (code != 0) {
    final why = said.isEmpty ? 'no stderr; is a DBus session reachable?' : said;
    guardLog('notify-send exited $code ($why); no desktop notification: $body');
    return false;
  }
  return true;
}

/// Mirrors the errors of [fetch] to [path], then announces the new ones.
Future<String> syncPhoneErrors(
  String path,
  Future<Object?> Function() fetch, {
  required Notify notify,
}) async {
  final errors = parsePhoneErrors(await fetch());
  final notified = readPhoneMirror(path).$2;
  final fresh = [
    for (final error in errors)
      if (!notified.contains(error.key)) error,
  ];
  // Only the keys still on the phone: a dropped error cannot come back with
  // the same first-seen. A failed write notifies nothing, or the same error
  // would pop up every minute.
  if (!writePhoneMirror(path, errors, {for (final e in errors) e.key})) {
    return 'mirror not written; not notifying';
  }
  for (final error in fresh) {
    final count = switch (error.count) {
      true => 'True',
      false => 'False',
      final number => '$number',
    };
    final device = String.fromCharCodes(error.device.runes.take(8));
    await notify(
      phoneErrorTitle,
      '${error.message}  ${Glyph.times}$count  ${error.firstSeen}  $device',
    );
  }
  return '${errors.length} kept, ${fresh.length} new';
}

/// [syncPhoneErrors], with every expected failure as a line.
///
/// Only the failure's type is told: its message can carry the URL and its
/// `?auth=`.
Future<String> syncPhoneErrorsQuietly(
  String path,
  Future<Object?> Function() fetch, {
  Notify notify = sendNotification,
}) async {
  String unavailable(Object error) {
    guardLog('phone errors unavailable: ${error.runtimeType}');
    return 'unavailable (${error.runtimeType})';
  }

  try {
    return await syncPhoneErrors(path, fetch, notify: notify);
  } on ConfigException catch (error) {
    return unavailable(error);
  } on RemoteSyncError catch (error) {
    return unavailable(error);
  } on E2eLockedError catch (error) {
    return unavailable(error);
  } on IOException catch (error) {
    return unavailable(error);
  } on FormatException catch (error) {
    return unavailable(error);
  }
}
