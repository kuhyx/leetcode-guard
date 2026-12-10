/// `POST /open`: the wrapper opens a lock row outside the app window.
///
/// The app window cannot resolve anything but loopback (`browserArgs`), so
/// it asks the wrapper. A problem page goes to `xdg-open`, landing in the
/// normal, filtered browser; a tutor link (`kuhytutor://review/s/m`, a
/// review or lesson row) goes to the tutor's launcher as
/// `tutor --route /review/s/m`, as the PC lock opens it. Only
/// `isProblemUrl` URLs and `tutorRouteOf` links pass: this endpoint is
/// reachable by any local process, so it must not be a generic launcher.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/src/problem_url.dart';
import 'package:leetcode_guard/src/tutor_route.dart';

/// Opens [url] outside the app window.
typedef UrlLauncher = Future<void> Function(String url);

/// Opens the tutor on a vetted [route] (`/review/s/m`).
typedef TutorLauncher = Future<void> Function(String route);

/// The tutor's launcher command, as `leetcode_guard._browser.TUTOR`.
const kTutorCommand = 'tutor';

/// Starts a detached process; [Process.start] in production.
typedef DetachedStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  ProcessStartMode mode,
});

/// A request body larger than this is refused unread: a problem URL with
/// its JSON wrapper is well under 200 bytes.
const kMaxOpenBody = 4096;

/// Hands [url] to `xdg-open` as one argument (no shell), detached so the
/// browser outlives nothing of ours.
Future<void> xdgOpen(String url, {DetachedStarter start = Process.start}) =>
    start('xdg-open', [url], mode: ProcessStartMode.detached);

/// The tutor launcher's path: the first `tutor` file on [path], else
/// `~/.local/bin/tutor` under [home] (where its installer puts it, and not
/// on the PATH an i3 or desktop-entry launch hands the wrapper). Null when
/// neither exists.
String? findTutor({
  required String? path,
  required String? home,
  bool Function(String file) isFile = _isFile,
}) {
  final candidates = [
    for (final dir in (path ?? '').split(':'))
      if (dir.isNotEmpty) '$dir/$kTutorCommand',
    if (home != null && home.isNotEmpty) '$home/.local/bin/$kTutorCommand',
  ];
  for (final file in candidates) {
    if (isFile(file)) return file;
  }
  return null;
}

bool _isFile(String file) => File(file).existsSync();

/// Runs `tutor --route <route>` detached, the route as one argument (no
/// shell), found by [findTutor] over [env] (this process's environment by
/// default). Throws a [ProcessException] when there is no tutor launcher,
/// so the request answers 500 and the row shows it failed.
Future<void> tutorOpen(
  String route, {
  DetachedStarter start = Process.start,
  Map<String, String>? env,
  bool Function(String file) isFile = _isFile,
}) async {
  final vars = env ?? Platform.environment;
  final tutor = findTutor(
    path: vars['PATH'],
    home: vars['HOME'],
    isFile: isFile,
  );
  if (tutor == null) {
    throw ProcessException(kTutorCommand, ['--route', route], 'not found');
  }
  await start(tutor, ['--route', route], mode: ProcessStartMode.detached);
}

/// Answers one `/open` request; the caller closes the response.
///
/// Requires POST and `application/json`, so a page in some other browser
/// tab cannot trigger it with a plain form post (a cross-origin JSON POST
/// needs a CORS preflight this server never grants).
Future<void> handleOpen(
  HttpRequest request,
  UrlLauncher launch,
  TutorLauncher openTutor,
) async {
  final response = request.response;
  if (request.method != 'POST') {
    response.statusCode = HttpStatus.methodNotAllowed;
    return;
  }
  if (request.headers.contentType?.mimeType != 'application/json') {
    response.statusCode = HttpStatus.unsupportedMediaType;
    return;
  }
  final bytes = <int>[];
  await for (final chunk in request) {
    bytes.addAll(chunk);
    if (bytes.length > kMaxOpenBody) {
      response.statusCode = HttpStatus.requestEntityTooLarge;
      return;
    }
  }
  final url = _urlIn(bytes) ?? '';
  final route = tutorRouteOf(url);
  if (isProblemUrl(url)) {
    await launch(url);
  } else if (route != null) {
    await openTutor(route);
  } else {
    response.statusCode = HttpStatus.badRequest;
    return;
  }
  response.statusCode = HttpStatus.noContent;
}

/// The `url` string of a `{"url": ...}` body, or null for anything else.
String? _urlIn(List<int> bytes) {
  try {
    final body = jsonDecode(utf8.decode(bytes));
    return body is Map && body['url'] is String ? body['url'] as String : null;
  } on FormatException {
    return null;
  }
}
