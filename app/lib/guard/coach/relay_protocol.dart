/// The seven request kinds and their limits
/// (DOCS-coach-relay.md 2 and 4).
///
/// [parseRequest] is the only door into the relay: a request is checked here,
/// field by field, before anything builds a path or reaches a model.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach_files.dart' show isBlank;

/// The request kinds that are ever run.
const requestKinds = [
  'session_start',
  'session_end',
  'chat',
  'grade_step',
  'hint',
  'reveal',
  'run_code',
  'phone_turn',
  'signin',
];

/// What kuhy did in a turn that the phone answered (`phone_turn`).
const phoneTurnKinds = ['opener', 'chat', 'hint'];

/// Who answered on the phone: his Claude there, or the small model.
const phoneVoices = ['claude', 'local'];

/// A ULID: 26 Crockford base-32 characters (no I, L, O, U).
final ridPattern = RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$');

/// A session id.
final sidPattern = RegExp(r'^\p{Nd}{8}-\p{Nd}{6}-[0-9a-f]{4}$', unicode: true);

/// The app's install uuid.
final devPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// A LeetCode slug.
final slugPattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

/// The longest slug.
const maxSlug = 100;

/// The most UTF-8 bytes of one text field.
const maxTextBytes = 8192;

/// The most bytes of a whole request.
const int maxReqBytes = 16 * 1024;

/// The most toolbox picks.
const maxPicks = 30;

/// The most characters of one pick.
const maxPickChars = 64;

/// The steps a grader reads.
const gradedSteps = [1, 2, 3, 5];

/// The step that takes picks instead of a text.
const toolboxStep = 3;

/// The error codes kuhy resends.
const retryableCodes = {'rate_limited', 'model_error'};

/// The rid is not a ULID: the request gets no result anywhere.
class BadRidError implements Exception {
  /// Why.
  const new(this.message);

  /// Why.
  final String message;

  @override
  String toString() => message;
}

/// Anything else wrong with a request; answered `bad_request`.
class BadRequestError implements Exception {
  /// Why.
  const new(this.message);

  /// Why.
  final String message;

  @override
  String toString() => message;
}

/// One validated request: only the fields its kind takes survive.
class Request {
  /// A checked request.
  const new(this.rid, this.kind, this.dev, this.body, this.transport);

  /// The ULID it is answered under.
  final String rid;

  /// One of [requestKinds].
  final String kind;

  /// The app's install uuid.
  final String dev;

  /// The fields of its kind.
  final Map<String, Object?> body;

  /// `desktop` (loopback API) or `phone` (RTDB).
  final String transport;
}

Never _bad(String message) => throw BadRequestError(message);

Map<String, Object?> _sid(Map<String, Object?> body) {
  final sid = body['session'];
  if (sid is! String || !sidPattern.hasMatch(sid)) {
    _bad('session must be a session id');
  }
  return {'session': sid};
}

String _text(Map<String, Object?> body, String key) {
  final value = body[key];
  if (value is! String || isBlank(value)) {
    _bad('$key must be a non-empty string');
  }
  if (utf8.encode(value).length > maxTextBytes) {
    _bad('$key is over $maxTextBytes bytes');
  }
  return value;
}

List<String> _picks(Map<String, Object?> body) {
  final picks = body['picks'];
  if (picks is! List<Object?> || picks.length > maxPicks) {
    _bad('picks must be a list of at most $maxPicks names');
  }
  return [
    for (final p in picks)
      if (p is String && p.isNotEmpty && p.runes.length <= maxPickChars)
        p
      else
        _bad('every pick must be a name of at most $maxPickChars chars'),
  ];
}

Map<String, Object?> _grade(Map<String, Object?> body) {
  final step = body['step'];
  if (step is! int || step < 1 || step > 5) _bad('step must be 1 to 5');
  final out = {..._sid(body), 'step': step};
  if (body.containsKey('force')) {
    if (body['force'] != true) _bad('force must be true when given');
    return {...out, 'force': true};
  }
  if (!gradedSteps.contains(step)) {
    _bad('step 4 is never graded: it passes on a LeetCode Accepted');
  }
  if (step == toolboxStep) return {...out, 'picks': _picks(body)};
  return {...out, 'answer': _text(body, 'answer')};
}

/// A turn that the phone answered while the PC was away. Only what was said
/// goes through: a grade, a step or any other field is dropped here, so no
/// phone can hand one over.
Map<String, Object?> _phoneTurn(Map<String, Object?> body) {
  final kind = body['kind'];
  if (!phoneTurnKinds.contains(kind)) _bad('unknown kind of phone turn');
  final by = body['by'];
  if (!phoneVoices.contains(by)) _bad('by must be claude or local');
  final at = body['at'];
  if (at is! int) _bad('at must be unix milliseconds');
  return {
    ..._sid(body),
    'kind': kind,
    'by': by,
    'at': at,
    'reply': _text(body, 'reply'),
    if (kind == 'chat') 'text': _text(body, 'text'),
    if (body['said'] == true) 'said': true,
  };
}

Map<String, Object?> _body(String kind, Map<String, Object?> body) {
  switch (kind) {
    case 'session_start':
      final slug = body['slug'];
      if (slug is! String ||
          slug.runes.length > maxSlug ||
          !slugPattern.hasMatch(slug)) {
        _bad('slug must be a LeetCode slug');
      }
      return {'slug': slug};
    case 'chat':
      return {..._sid(body), 'text': _text(body, 'text')};
    case 'phone_turn':
      return _phoneTurn(body);
    case 'signin':
      return {'session': _text(body, 'session'), 'csrf': _text(body, 'csrf')};
    case 'run_code':
      return {..._sid(body), 'code': _text(body, 'code')};
    case 'grade_step':
      return _grade(body);
    default:
      return _sid(body);
  }
}

/// The validated request in [raw] (a decoded `req` object).
///
/// Throws [BadRidError] when there is no valid rid to answer under and
/// [BadRequestError] for every other problem.
Request parseRequest(Object? raw, String transport) {
  if (raw is! Map<String, Object?> || raw['rid'] is! String) {
    throw const BadRidError('a request needs a rid');
  }
  final rid = raw['rid']! as String;
  if (!ridPattern.hasMatch(rid)) {
    throw const BadRidError('the rid is not a ULID');
  }
  if (utf8.encode(unicodeJson(raw)).length > maxReqBytes) {
    _bad('the request is over $maxReqBytes bytes');
  }
  final kind = raw['kind'];
  final dev = raw['dev'];
  final body = raw['body'];
  if (kind is! String || !requestKinds.contains(kind)) {
    _bad('unknown request kind');
  }
  if (dev is! String || !devPattern.hasMatch(dev)) {
    _bad("dev must be the app's install uuid");
  }
  if (body is! Map<String, Object?>) _bad('body must be an object');
  return Request(rid, kind, dev, _body(kind, body), transport);
}

/// A success result.
Map<String, Object?> okResult(
  Map<String, Object?> data, {
  required int at,
  required int stateRev,
}) => {'ok': true, 'at': at, 'state_rev': stateRev, 'data': data};

/// An error result; [error] is shown to kuhy as it stands.
Map<String, Object?> failureResult(
  String code,
  String error, {
  required int at,
  bool retry = false,
  Map<String, Object?> extra = const {},
}) => {
  'ok': false,
  'at': at,
  'code': code,
  'error': error,
  'retry': retry,
  ...extra,
};

/// Whether an error with [code] is one kuhy resends (as a NEW rid).
bool okRetryable(String code) => retryableCodes.contains(code);
