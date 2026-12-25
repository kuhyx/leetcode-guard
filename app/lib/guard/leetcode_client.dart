/// The one place that talks to LeetCode (`_leetcode.py`, `_throttle.py`).
///
/// Everything else takes a [Post], so its tests need no network.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/queries.dart';

/// Where the questions go.
final leetCodeAddress = Uri.https('leetcode.com', '/graphql/');

/// Asks LeetCode one question. Never throws.
typedef Post = Future<Answer> Function(String query, Json variables);

/// What came back, with each way to fail in a field of its own.
class Answer {
  /// An answer with [data], or with what went wrong instead.
  const new({this.data, this.errors = const [], this.transportError});

  /// Sorts the [body] of an HTTP answer with [status].
  factory read(int status, String body) {
    Answer broken(String log, String error) {
      guardLog(log);
      return Answer(transportError: error);
    }

    if (status != HttpStatus.ok) {
      return broken('LeetCode returned HTTP $status', 'HTTP $status');
    }
    final Object? read;
    try {
      read = jsonDecode(body);
    } on FormatException catch (error) {
      return broken(
        'LeetCode returned non-JSON: ${error.message}',
        'LeetCode returned non-JSON',
      );
    }
    if (read is! Json) {
      return broken(
        'LeetCode returned JSON that is not an object',
        'LeetCode returned a non-object JSON body',
      );
    }
    if (read['errors'] case final List<Object?> raw when raw.isNotEmpty) {
      final errors = [
        for (final one in raw)
          if (one case {'message': final Object message})
            '$message'
          else if (one is String)
            one
          else
            jsonEncode(one),
      ];
      guardLog('LeetCode rejected the query: ${errors.join('; ')}');
      return Answer(errors: errors);
    }
    final data = read['data'];
    return Answer(data: data is Json ? data : null);
  }

  /// The answer itself. Null alone is no error and no "no": an old session
  /// gets HTTP 200 and nothing, so it always means "unknown".
  final Json? data;

  /// What LeetCode had against the question.
  final List<String> errors;

  /// What went wrong on the way, in plain words.
  final String? transportError;

  /// Whether there is an answer to use.
  bool get ok => transportError == null && errors.isEmpty && data != null;
}

/// Keeps [interval] between two questions. LeetCode gives no sign before it
/// blocks someone, so the guard paces itself.
class Throttle {
  /// A limiter; tests bring their own [now] and [sleep].
  new(
    this.interval, {
    Duration Function()? now,
    Future<void> Function(Duration)? sleep,
  }) : _now = now ?? (() => _watch.elapsed),
       _sleep = sleep ?? Future<void>.delayed;

  /// Never the wall clock, which can be set back.
  static final _watch = Stopwatch()..start();

  /// The shortest time between two questions.
  final Duration interval;

  final Duration Function() _now;
  final Future<void> Function(Duration) _sleep;
  Duration? _free;

  /// Waits for its turn, and says for how long it did.
  Future<Duration> wait() async {
    final now = _now();
    final free = _free;
    final left = free == null || free <= now ? Duration.zero : free - now;
    _free = now + left + interval;
    if (left > Duration.zero) await _sleep(left);
    return left;
  }
}

/// One session for as long as the program runs: LeetCode hands out cookies on
/// the first contact, and a new visitor each time looks like a robot.
class LeetCodeClient {
  /// A client, signed in when there are [cookies].
  new({
    this.cookies,
    Throttle? throttle,
    Uri? address,
    this.timeout = const Duration(seconds: 15),
  }) : address = address ?? leetCodeAddress,
       _throttle = throttle ?? Throttle(const Duration(milliseconds: 500)) {
    if (cookies case (:final session, :final csrf)) {
      _jar.addAll({sessionCookie: session, csrfCookie: csrf});
    }
  }

  /// The credentials, if any.
  final Cookies? cookies;

  /// Where the questions go.
  final Uri address;

  /// How long one question may take.
  final Duration timeout;

  final Throttle _throttle;
  final Map<String, String> _jar = {};
  final HttpClient _http = HttpClient()
    ..userAgent = 'Mozilla/5.0 (X11; Linux x86_64) leetcode-guard/1.0';

  /// Asks one question: a [Post].
  Future<Answer> post(String query, Json variables) async {
    await _throttle.wait();
    try {
      final (status, body) = await _send(
        jsonEncode({'query': query, 'variables': variables}),
      ).timeout(timeout);
      return Answer.read(status, body);
    } on Exception catch (error) {
      guardLog('LeetCode request failed: $error');
      return Answer(transportError: 'network error: $error');
    }
  }

  Future<(int, String)> _send(String body) async {
    final request = await _http.postUrl(address);
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.refererHeader, 'https://leetcode.com/problemset/all/');
    if (cookies case (:final csrf, session: _)) {
      request.headers.set('x-csrftoken', csrf);
    }
    if (_jar.isNotEmpty) {
      request.headers.set(
        HttpHeaders.cookieHeader,
        [for (final MapEntry(:key, :value) in _jar.entries) '$key=$value']
            .join('; '),
      );
    }
    request.write(body);
    final response = await request.close();
    // By hand: `response.cookies` throws on a value it finds odd.
    for (final set in response.headers['set-cookie'] ?? const <String>[]) {
      final pair = set.split(';').first;
      final at = pair.indexOf('=');
      if (at > 0) _jar[pair.substring(0, at).trim()] = pair.substring(at + 1);
    }
    return (response.statusCode, await utf8.decodeStream(response));
  }

  /// Ends the session.
  void close() => _http.close(force: true);
}

/// Whether [post] really reaches LeetCode: the login page of a hotel network
/// answers too, but not with this. Anything else is a "no", the strict side.
Future<bool> looksLikeLeetCode(Post post) async {
  final answer = await post(identityQuery, const {});
  if (answer.data case final data?) {
    return data.containsKey('allQuestionsCount');
  }
  final reason = answer.transportError ?? answer.errors.join('; ');
  guardLog(
    'identity probe got no GraphQL data '
    '(${reason.isEmpty ? 'empty payload' : reason})',
  );
  return false;
}
