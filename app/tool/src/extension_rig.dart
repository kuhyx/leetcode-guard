/// A mock leetcode.com, a headless browser with a copy of the extension, and a
/// profile of its own: what the checks of `extension/` share.
///
/// Never the profile or the display of the user. The scratch folder is on the
/// data disk, as a browser profile is big.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The checkout that the checks belong to.
final String repo = File.fromUri(Platform.script).parent.parent.parent.path;

/// The problem that the browser opens.
const problem = 'two-sum';

/// The constants of the shipped extension, and what the copy has instead.
///
/// Port 8782 belongs to the live service. The beat is 4 s, not 2 s: a beat
/// within 3 s of a route change must come from the route poll, not from a tick.
List<(String, String, String)> _rewrites(int port) => [
  ('manifest.json', 'http://127.0.0.1:8782/*', 'http://127.0.0.1:$port/*'),
  ('sw.js', 'http://127.0.0.1:8782/beat', 'http://127.0.0.1:$port/beat'),
  (
    'relay.js',
    'const BEAT_INTERVAL_MS = 60000;',
    'const BEAT_INTERVAL_MS = 4000;',
  ),
];

/// Says one line.
void say(String line) => stdout.writeln(line);

/// A check that could not begin.
final class SetupError implements Exception {
  /// Names what is missing.
  const new(this.message);

  /// What is missing.
  final String message;

  @override
  String toString() => 'setup: $message';
}

/// Waits until [done] says yes; false when [limit] has passed.
Future<bool> waitFor(
  FutureOr<bool> Function() done, {
  Duration limit = const Duration(seconds: 15),
}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < limit) {
    if (await done()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return false;
}

/// Runs [body] with a scratch folder that is gone after it.
Future<T> withScratch<T>(Future<T> Function(String folder) body) async {
  final home = Directory(
    '${Platform.environment['HOME']}/data/claude-scratch/extension-check',
  )..createSync(recursive: true);
  final folder = home.createTempSync('run');
  try {
    return await body(folder.path);
  } finally {
    await _remove(folder);
  }
}

/// The browser may still write its profile while the folder goes.
Future<void> _remove(Directory folder) async {
  for (var i = 0; ; i++) {
    try {
      folder.deleteSync(recursive: true);
      return;
    } on FileSystemException catch (error) {
      if (i == 20) {
        say('note: ${folder.path} stays: ${error.osError?.message}');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

/// Copies the folder [from] to [to], which must not be there.
void copyFolder(String from, String to) {
  Directory(to).createSync(recursive: true);
  for (final entry in Directory(from).listSync()) {
    final target = '$to/${entry.uri.pathSegments.lastWhere((p) => p != '')}';
    if (entry is Directory) {
      copyFolder(entry.path, target);
    } else if (entry is File) {
      entry.copySync(target);
    }
  }
}

/// Puts the current extension into [folder], with its beats sent to [port].
///
/// A constant that is not there stops the check: after a refactor it would
/// else test the real port without a word.
void putExtension(String folder, int port) {
  copyFolder('$repo/extension', folder);
  for (final (name, shipped, text) in _rewrites(port)) {
    final file = File('$folder/$name');
    final now = file.readAsStringSync();
    if (!now.contains(shipped)) {
      throw SetupError('$name has no "$shipped": nothing to change');
    }
    file.writeAsStringSync(now.replaceAll(shipped, text));
  }
}

/// Serves `https://leetcode.com` on a free port, with a certificate that is
/// made in [folder]. [answer] must end each request.
Future<HttpServer> mockSite(
  String folder,
  void Function(HttpRequest request) answer,
) async {
  final made = await Process.run('/usr/bin/openssl', [
    ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1'],
    ...['-keyout', '$folder/key.pem', '-out', '$folder/cert.pem'],
    ...['-subj', '/CN=leetcode.com'],
  ]);
  if (made.exitCode != 0) throw SetupError('no certificate: ${made.stderr}');
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    SecurityContext()
      ..useCertificateChain('$folder/cert.pem')
      ..usePrivateKey('$folder/key.pem'),
  );
  // A browser that stops in the middle of a handshake is no fault.
  server.listen(
    answer,
    onError: (Object error) => say('note: mock site: $error'),
  );
  return server;
}

/// Answers [request] with [body].
void reply(HttpRequest request, String body, {ContentType? type}) {
  request.response
    ..headers.contentType = type ?? ContentType.html
    ..write(body);
  unawaited(request.response.close());
}

/// One beat that the extension sent.
typedef Beat = ({String method, String path, String origin, String body});

/// Stands in for the listener of the guard, and keeps every beat.
final class BeatListener {
  new _(this._server);

  final HttpServer _server;

  /// Every beat so far.
  final List<Beat> beats = [];

  /// Where it listens.
  int get port => _server.port;

  /// Starts on a free port.
  static Future<BeatListener> start() async {
    final listener = BeatListener._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    listener._server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      if (request.method == 'POST') {
        listener.beats.add((
          method: request.method,
          path: request.uri.path,
          origin: request.headers.value('origin') ?? '',
          body: body,
        ));
      }
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
    });
    return listener;
  }

  /// Stops it.
  Future<void> close() => _server.close(force: true);
}

/// Runs [body] while a headless browser shows [url] of the mock site.
Future<T> browsing<T>(
  Future<T> Function() body, {
  required String browser,
  required String profile,
  required String extension,
  required int site,
  String url = 'https://leetcode.com/problems/$problem/',
  bool devTools = false,
}) async {
  final process = await Process.start(browser, [
    '--headless=new',
    '--mute-audio',
    '--no-first-run',
    '--disable-gpu',
    if (devTools) '--remote-debugging-port=0',
    '--user-data-dir=$profile',
    '--load-extension=$extension',
    '--host-resolver-rules=MAP leetcode.com 127.0.0.1:$site',
    '--ignore-certificate-errors',
    url,
  ]);
  unawaited(process.stdout.drain<void>());
  unawaited(process.stderr.drain<void>());
  final T found;
  try {
    found = await body();
  } finally {
    process.kill();
    await process.exitCode.timeout(const Duration(seconds: 10));
  }
  // A start on a profile that is still held only opens a tab in that browser.
  if (!await waitFor(() => !_held(profile))) {
    throw SetupError('the browser still holds $profile');
  }
  return found;
}

/// Whether a live browser has [profile]: the link names its host and process.
///
/// A browser that was ended leaves the link, so the link alone says nothing.
bool _held(String profile) {
  final link = Link('$profile/SingletonLock');
  try {
    final pid = link.targetSync().split('-').last;
    return Directory('/proc/$pid').existsSync();
  } on FileSystemException {
    return false;
  }
}

/// The DevTools connection to the page of leetcode.com.
final class Page {
  new _(this._socket) : _replies = StreamIterator(_socket);

  final WebSocket _socket;
  final StreamIterator<dynamic> _replies;
  int _last = 0;

  /// Finds the page through the port file that the browser writes.
  static Future<Page> of(String profile) async {
    final file = File('$profile/DevToolsActivePort');
    String? found;
    await waitFor(() async {
      if (!file.existsSync()) return false;
      final port = int.tryParse(file.readAsStringSync().split('\n').first);
      if (port == null) return false;
      for (final target in await _targets(port)) {
        if (target
            case {
              'type': 'page',
              'url': final String url,
              'webSocketDebuggerUrl': final String socket,
            }
            when url.contains('leetcode.com')) {
          found = socket;
        }
      }
      return found != null;
    });
    final socket = found;
    if (socket == null) throw const SetupError('no leetcode.com page in 15 s');
    return Page._(await WebSocket.connect(socket));
  }

  static Future<List<dynamic>> _targets(int port) async {
    final client = HttpClient();
    try {
      final request = await client.get('127.0.0.1', port, '/json/list');
      final text = await utf8.decoder.bind(await request.close()).join();
      return jsonDecode(text) as List<dynamic>;
    } finally {
      client.close();
    }
  }

  /// Runs one command and waits for its answer.
  Future<void> call(String method, Map<String, Object> params) async {
    final id = ++_last;
    _socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
    while (await _replies.moveNext().timeout(const Duration(seconds: 10))) {
      final reply = jsonDecode(_replies.current as String);
      if (reply case {'id': final int of} when of == id) {
        if (reply case {'error': final Object error}) {
          throw SetupError('$method: $error');
        }
        return;
      }
    }
    throw SetupError('$method: the page closed the connection');
  }

  /// Ends the connection.
  Future<void> close() => _socket.close();
}
