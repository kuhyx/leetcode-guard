/// Signing into Firebase, healing from a sibling app's session
/// (`_firebase_session.py`, with the parts of crdt_sync it leans on).
///
/// The session cache is read and written here and not by crdt_sync's Dart
/// store, because that writes the expiry with a `Z` where Python writes
/// `+00:00`. A sibling's cache is read, never written.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

const _cacheName = 'firebase_auth.json';

/// Builds a signed-in client for one app.
typedef ClientFor = Future<FirebaseRestClient> Function(String appName);

/// Exchanges a borrowed refresh token for a session of our own.
typedef Mint = Future<FirebaseCredentials> Function(String refreshToken);

/// [time] in UTC as Python's `isoformat` writes it.
String pythonUtc(DateTime time) {
  final utc = time.toUtc();
  final text = utc.toIso8601String();
  final micros = utc.millisecond * 1000 + utc.microsecond;
  final fraction = micros == 0 ? '' : '.${'$micros'.padLeft(6, '0')}';
  return '${text.substring(0, 19)}$fraction+00:00';
}

/// One app's session cache, a file only the owner can read.
class SessionFile implements FirebaseCredentialStore {
  /// The cache at [path].
  const new(this.path);

  /// The file.
  final String path;

  @override
  Future<FirebaseCredentials?> load() async {
    try {
      if (jsonDecode(readText(path)) case {
        'id_token': final String id,
        'refresh_token': final String refresh,
        'expires_at': final String expires,
      }) {
        final at = parseIso(expires);
        if (at != null) {
          return FirebaseCredentials(
            idToken: id,
            refreshToken: refresh,
            expiresAt: at.toUtc(),
          );
        }
      }
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    return null;
  }

  @override
  Future<void> save(FirebaseCredentials credentials) async {
    File(path).parent.createSync(recursive: true);
    writeAtomically(
      path,
      plainJson({
        'id_token': credentials.idToken,
        'refresh_token': credentials.refreshToken,
        'expires_at': pythonUtc(credentials.expiresAt),
      }),
    );
  }

  @override
  Future<void> clear() async {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  }
}

/// [_inner] with a limit on every wait, told as the [http.ClientException]
/// that crdt_sync catches.
class TimedClient extends http.BaseClient {
  /// Waits [timeout] at most for [_inner].
  new(this._inner, this.timeout);

  final http.Client _inner;

  /// The longest silence.
  final Duration timeout;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Never late(Object _) =>
        throw http.ClientException('timed out after $timeout', request.url);
    final answer = await _inner
        .send(request)
        .timeout(timeout)
        .onError<TimeoutException>((error, _) => late(error));
    return http.StreamedResponse(
      answer.stream
          .timeout(timeout)
          .handleError(late, test: (error) => error is TimeoutException),
      answer.statusCode,
      contentLength: answer.contentLength,
      request: answer.request,
      headers: answer.headers,
      reasonPhrase: answer.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// The Firebase sessions of one home folder.
class FirebaseSessions {
  /// Sessions under [files], talking over [client].
  const new(this.files, this.client);

  /// Whose files.
  final GuardFiles files;

  /// The network, with its time limit.
  final http.Client client;

  /// Where every app keeps its cache.
  String get configRoot => '${files.home}/.config';

  /// The shared Firebase settings.
  String get configPath => '$configRoot/crdt-sync/firebase.json';

  /// The cache of [appName].
  SessionFile cacheOf(String appName) =>
      SessionFile('$configRoot/$appName/$_cacheName');

  /// The shared settings; [ConfigException] when unusable.
  FirebaseConfig loadConfig() {
    final String text;
    try {
      text = readText(configPath);
    } on FileSystemException catch (error) {
      throw ConfigException('$configPath could not be read: ${error.message}');
    } on FormatException {
      throw ConfigException('$configPath is not UTF-8');
    }
    return FirebaseConfig.parse(text);
  }

  String _password() {
    final path = '$configRoot/crdt-sync/password';
    final String password;
    try {
      password = pythonStrip(readText(path));
    } on FileSystemException catch (error) {
      throw ConfigException('$path could not be read: ${error.message}');
    }
    if (password.isEmpty || password.contains('PASTE_')) {
      throw ConfigException(
        '$path is empty or still holds the scaffold placeholder',
      );
    }
    return password;
  }

  FirebaseRestClient _client(
    FirebaseConfig config,
    FirebaseTokenProvider auth,
  ) => FirebaseRestClient(
    databaseUrl: config.databaseUrl,
    auth: auth,
    httpClient: client,
  );

  /// A client for [appName], signing in with the password only when there is
  /// no cached session.
  Future<FirebaseRestClient> clientFor(String appName) async {
    final config = loadConfig();
    final auth = FirebaseTokenProvider(
      apiKey: config.apiKey,
      store: cacheOf(appName),
      httpClient: client,
    );
    if (!await auth.hasSession()) {
      await auth.signIn(email: config.email, password: _password());
    }
    return _client(config, auth);
  }

  /// A new session from a borrowed [refreshToken].
  Future<FirebaseCredentials> mint(String refreshToken) async {
    final store = InMemoryCredentialStore(
      FirebaseCredentials(
        idToken: '',
        refreshToken: refreshToken,
        expiresAt: DateTime.utc(1970),
      ),
    );
    await FirebaseTokenProvider(
      apiKey: loadConfig().apiKey,
      store: store,
      httpClient: client,
    ).idToken();
    // The provider saves what it refreshed, or throws.
    return (await store.load())!;
  }

  /// Every other app's cache, most recently refreshed first.
  List<({String app, String path})> _siblings(String skip) {
    final root = Directory(configRoot);
    if (!root.existsSync()) return const [];
    final found = <({String app, String path, DateTime at})>[];
    for (final folder in root.listSync()) {
      final app = folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
      final path = '${folder.path}/$_cacheName';
      final stat = FileStat.statSync(path);
      if (app == skip || stat.type == FileSystemEntityType.notFound) continue;
      found.add((app: app, path: path, at: stat.modified));
    }
    found.sort((a, b) {
      final newer = b.at.compareTo(a.at);
      return newer != 0 ? newer : a.app.compareTo(b.app);
    });
    return [for (final one in found) (app: one.app, path: one.path)];
  }

  /// Seeds [appName]'s cache from the first sibling whose token still works;
  /// the donor's name, or null.
  Future<String?> adoptSibling(String appName, {Mint? mint}) async {
    for (final (:app, :path) in _siblings(appName)) {
      final borrowed = await SessionFile(path).load();
      if (borrowed == null) continue;
      final FirebaseCredentials fresh;
      try {
        fresh = await (mint ?? this.mint)(borrowed.refreshToken);
      } on FirebaseAuthError catch (error) {
        guardLog("$app's refresh token was rejected: ${error.message}");
        continue;
      }
      await cacheOf(appName).save(fresh);
      return app;
    }
    return null;
  }

  /// A signed-in client for [appName], healing a missing session once.
  ///
  /// Throws [ConfigException] or [FirebaseAuthError].
  Future<FirebaseRestClient> connect(
    String appName, {
    ClientFor? clientFor,
    Mint? mint,
  }) async {
    final build = clientFor ?? this.clientFor;
    try {
      return await build(appName);
    } on Exception catch (error) {
      if (error is! ConfigException && error is! FirebaseAuthError) rethrow;
      guardLog(
        "no Firebase session for $appName ($error); borrowing a sibling app's",
      );
    }
    final donor = await adoptSibling(appName, mint: mint);
    if (donor == null) {
      throw FirebaseAuthError(
        'no sibling app under $configRoot holds a live Firebase session',
      );
    }
    guardLog("rebuilt the Firebase session for $appName from $donor's cache");
    return await build(appName);
  }
}
