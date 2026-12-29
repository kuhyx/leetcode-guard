// coverage:ignore-file
// Bootstrap only: picks the platform's source and binds the plugins
// (url_launcher, the keystore) that `flutter test` has no binding for.
// Everything it wires is tested through LeetGuardApp's injected seams.
import 'dart:async';

import 'package:crdt_sync/crdt_sync.dart'
    show checkSyncNamespace, syncNamespace;
import 'package:crdt_sync_flutter/crdt_sync_flutter.dart'
    show AppErrorsConfig, E2ePassphraseButton, installAppErrors;
import 'package:flutter/foundation.dart';
import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/device_id.dart';
import 'package:leetcode_guard/src/coach/local_store.dart';
import 'package:leetcode_guard/src/coach/phone/open_phone.dart'
    if (dart.library.io) 'package:leetcode_guard/src/coach/phone/open_phone_io.dart';
import 'package:leetcode_guard/src/coach/rtdb_transport.dart';
import 'package:leetcode_guard/src/coach/sign_in.dart';
import 'package:leetcode_guard/src/coach/wrapper_transport.dart';
import 'package:leetcode_guard/src/data/app_error_report.dart';
import 'package:leetcode_guard/src/data/app_errors.dart';
import 'package:leetcode_guard/src/data/e2e_stores.dart';
import 'package:leetcode_guard/src/data/external_launch.dart';
import 'package:leetcode_guard/src/data/firebase_backend.dart';
import 'package:leetcode_guard/src/data/firebase_snapshot_source.dart';
import 'package:leetcode_guard/src/data/google_sign_in_backend.dart';
import 'package:leetcode_guard/src/data/hash_gated_source.dart';
import 'package:leetcode_guard/src/data/snapshot_cache.dart';
import 'package:leetcode_guard/src/data/wrapper_snapshot_source.dart';
import 'package:leetcode_guard/src/data/wrapper_url_opener.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:leetcode_guard/src/sync/login_mirror_setup.dart';
import 'package:leetcode_guard/src/ui/app.dart';
import 'package:leetcode_guard/src/ui/coach_page.dart';
import 'package:leetcode_guard/src/ui/problem_opener.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sync_settings_ui/sync_settings_ui.dart';

/// Entry point.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Sync the login mirror (survives uninstall via /sdcard/kuhy-sync/login.json).
  // Asks for all-files access once when the mirror is unavailable.
  await setUpLoginMirror();
  // Every error and every wait over 1 s goes to the PC's app-errors ingest,
  // which files a board ticket (kuhyx/utils DOCS-app-errors.md). The release
  // build passes the versionCode and name as dart-defines (release-apk.yml).
  // Queued in prefs on both platforms; only the phone uploads (below).
  final errors = await installAppErrors(
    const AppErrorsConfig(
      app: 'leetcode-guard-app',
      repo: 'kuhyx/leetcode-guard',
      package: 'leetcode_guard',
      // 0 unless the release build passes --dart-define=APP_BUILD.
      // ignore: avoid_redundant_argument_values
      build: int.fromEnvironment('APP_BUILD'),
      version: String.fromEnvironment('APP_VERSION'),
    ),
  );
  // Fail closed on a bad SYNC_NAMESPACE before any screen or request.
  checkSyncNamespace(syncNamespace);
  // Desktop is this web build in a Chrome window: the wrapper that served
  // the page reads the exporter's local file, so the desktop never touches
  // Firebase or a credential. Its window resolves loopback only, so links
  // go out through the wrapper to the system (filtered) browser.
  //
  // The phone polls Firebase, re-downloading the status only when its hash
  // moves. Its errors are kept and sent to leetcode-guard/app_errors-e2e/
  // <dev> on the next contact, for the desktop to notify about. Both are
  // sealed under one key, unlocked once per run (e2e_stores.dart).
  final devices = PrefsDeviceId();
  final stores = SealedStores(open: openFirebase);
  // The desktop never touches Firebase or a credential; its reports stay
  // queued (the Tk gate reports for the PC as leetcode-guard).
  if (!kIsWeb) {
    errors.connect(
      sink: () async => (await openFirebase())?.patchValues,
      deviceId: devices.deviceId,
    );
  }
  final reporter = kIsWeb
      ? null
      : RtdbErrorReporter(log: AppErrorLog(), devices: devices, stores: stores);
  final source = kIsWeb
      ? WrapperSnapshotSource(base: Uri.base)
      : HashGatedSource(FirebaseSnapshotSource(stores: stores));
  // The coach relay: the wrapper's /coach/* on the desktop, RTDB on the
  // phone (DOCS-coach-relay.md).
  final rtdb = kIsWeb
      ? null
      : RtdbCoachTransport(
          open: openFirebase,
          databaseUrl: kProject.databaseUrl,
        );
  final coach = CoachController(
    transport: rtdb ?? WrapperCoachTransport(base: Uri.base),
    devices: devices,
    reporter: reporter,
    phone: openPhone(),
    // The outbox and the last thread, on the device (offline-first).
    store: PrefsCoachStore(),
  );
  // One pass at launch: reads the local copy, sends a request a previous
  // run left unsent and refreshes the kept thread, coach screen or not.
  unawaited(coach.refresh());
  final navigator = GlobalKey<NavigatorState>();
  final status = StatusController(
    source: source,
    cache: PrefsSnapshotCache(),
    reporter: reporter,
    pollEvery: kIsWeb ? kDesktopPollEvery : kPollEvery,
  );
  runApp(
    LeetGuardApp(
      controller: status,
      errors: errors,
      // A tap-to-throw button for checking the board report on a phone.
      debugThrow: kDebugMode || const bool.fromEnvironment('DEBUG_THROW'),
      lockAction: kIsWeb
          ? null
          : ValueListenableBuilder<bool>(
              valueListenable: stores.locked,
              builder: (_, locked, _) => E2ePassphraseButton(
                locked: locked,
                onSaved: () {
                  stores.reset();
                  unawaited(status.refresh());
                },
              ),
            ),
      coach: coach,
      navigatorKey: navigator,
      // Problems open in the in-app LeetCode view on the phone (no browser
      // at home); the tutor's links go to the tutor app.
      openUrl: kIsWeb
          ? WrapperUrlOpener(base: Uri.base).call
          : InAppProblemOpener(
              navigator: navigator,
              fallback: openExternally,
              signIn: SignInSender(transport: rtdb!, devices: devices).send,
              coach: (openUrl) =>
                  CoachPage(status: status, coach: coach, openUrl: openUrl),
            ).call,
      settingsBuilder: kIsWeb
          ? null
          : (_) => SyncSettingsScreen(
              accountLoader: loadAccount,
              accountSaver: saveAccount,
              accountClearer: clearAccount,
              sessionProbe: isFirebaseConfigured,
              firebaseFactory: openFirebase,
              googleFirebaseFactory: openFirebaseWithGoogle,
              googleAvailable: googleSignInSupported,
            ),
    ),
  );
}
