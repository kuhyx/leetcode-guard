/// The read-only MCP server exposing the gate's state (`_mcp.py`): JSON-RPC,
/// one message a line, answering as the Python SDK does.
///
/// Read only: no tool grants a credit, unlocks or writes a file, the
/// suggestions come from the cache, so nothing fetches, and no tool returns a
/// token, a cookie or a key.
library;

import 'dart:convert';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/coach_reviews.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/mcp_tools.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/solve_report.dart';
import 'package:leetcode_guard/guard/status.dart';
import 'package:leetcode_guard/guard/status_model.dart';
import 'package:leetcode_guard/guard/status_text.dart';
import 'package:leetcode_guard/guard/status_unit.dart';

/// The protocol versions echoed back; any other gets the last one.
const _versions = ['2024-11-05', '2025-03-26', '2025-06-18', '2025-11-25'];

/// The methods whose parameters are checked before anything else.
const _checked = {
  'ping',
  'initialize',
  'tools/list',
  'tools/call',
  'resources/list',
  'prompts/list',
  'resources/templates/list',
  'resources/read',
  'prompts/get',
};

/// Unicode's white space, which is what pydantic trims off a number.
const _space =
    r'[\t-\r \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';
final _padding = RegExp('^$_space+|$_space+\$');
final _integer = RegExp(r'^[+-]?\d+(?:_\d+)*(?:\.0+)?$');

/// A string Python's `json.loads` reads as null, a list or an object.
final _jsonBlank = RegExp(r'^[ \t\n\r]*(?:null[ \t\n\r]*$|[\[{])');

/// The most digits pydantic reads as a number.
const _maxDigits = 4300;

/// A limit beyond any list; larger ones mean the same.
const int _everything = 1 << 31;

/// A `limit` that pydantic refuses, as its error type and message.
typedef _Refused = (String type, String message);

const _Refused _notInt = ('int_type', 'Input should be a valid integer');
const _Refused _unparsed = (
  'int_parsing',
  'Input should be a valid integer, unable to parse string as an integer',
);
const _Refused _fraction = (
  'int_from_float',
  'Input should be a valid integer, got a number with a fractional part',
);
const _Refused _tooLong = (
  'int_parsing_size',
  'Unable to parse input string as an integer, exceeded maximum size',
);
const _Refused _infinite = ('finite_number', 'Input should be a finite number');

/// [value] as pydantic reads an `int` argument: the number, or why not.
(int, _Refused?) _limit(Object? value) {
  switch (value) {
    case final bool flag:
      return (flag ? 1 : 0, null);
    case final int number:
      return (number.clamp(-_everything, _everything), null);
    case final double number:
      if (!number.isFinite) return (0, _infinite);
      if (number != number.truncateToDouble()) return (0, _fraction);
      // 2^63: from here on pydantic has no 64-bit number to give.
      if (number.abs() >= 9223372036854775808.0) return (0, _tooLong);
      return (number.toInt().clamp(-_everything, _everything), null);
    case final String text:
      return _parsedLimit(text);
    default:
      return (0, _notInt);
  }
}

(int, _Refused?) _parsedLimit(String text) {
  if (_isJsonBlank(text)) return (0, _notInt);
  final trimmed = text.replaceAll(_padding, '');
  if (!_integer.hasMatch(trimmed)) return (0, _unparsed);
  final whole = trimmed.split('.').first.replaceAll('_', '');
  final digits = whole.replaceFirst(RegExp('^[+-]?0*'), '');
  if (digits.length > _maxDigits) return (0, _tooLong);
  final size = BigInt.parse(digits.isEmpty ? '0' : digits);
  final capped = size > BigInt.from(_everything) ? _everything : size.toInt();
  return (whole.startsWith('-') ? -capped : capped, null);
}

/// Whether the SDK turns [text] into null, a list or an object before it
/// reaches pydantic.
bool _isJsonBlank(String text) {
  if (!_jsonBlank.hasMatch(text)) return false;
  try {
    decodeLine(text);
    return true;
  } on FormatException catch (error) {
    guardLog('limit is not JSON, read as a number: $error');
    return false;
  }
}

/// Whether a text of [value] holds half of a surrogate pair.
bool _loneSurrogate(Object? value) => switch (value) {
  final String text => text.runes.any((r) => r >= 0xd800 && r <= 0xdfff),
  final List<Object?> list => list.any(_loneSurrogate),
  final Map<String, Object?> map =>
    map.keys.any(_loneSurrogate) || map.values.any(_loneSurrogate),
  _ => false,
};

bool _validParams(String method, Map<String, Object?>? params) {
  if (!_checked.contains(method)) return true;
  if (params?['_meta'] is! Map<String, Object?>?) return false;
  return switch (method) {
    'tools/call' =>
      params?['name'] is String &&
          params?['arguments'] is Map<String, Object?>?,
    'initialize' =>
      params?['protocolVersion'] is String &&
          params?['capabilities'] is Map<String, Object?> &&
          switch (params?['clientInfo']) {
            {'name': String _, 'version': String _} => true,
            _ => false,
          },
    'resources/read' => params?['uri'] is String,
    'prompts/get' => params?['name'] is String,
    'ping' => true,
    _ => params?['cursor'] is String?,
  };
}

Map<String, Object?> _text(Object? value) => {'text': value, 'type': 'text'};

Map<String, Object?> _failed(String message) => {
  'content': [_text(message)],
  'isError': true,
};

Map<String, Object?> _answered(Object? structured, Iterable<Object?> blocks) =>
    {
      'content': [for (final block in blocks) _text(jsonEncode(block))],
      'isError': false,
      'structuredContent': structured,
    };

/// A JSON-RPC error.
class _Refusal {
  const new(this.code, this.message, [this.data]);

  final int code;
  final String message;
  final Object? data;

  Map<String, Object?> get map => {
    'code': code,
    'message': message,
    'data': ?data,
  };
}

const _badParams = _Refusal(-32602, 'Invalid request parameters', '');

/// One client's connection.
class _Session {
  new(this._files, this._paths, this._key, this._clock);

  final GuardFiles _files;
  final OrderPaths _paths;
  final HmacKey? Function() _key;
  final DateTime Function() _clock;
  bool _ready = false;

  /// The reply to [message]; null when it gets none.
  Future<Map<String, Object?>?> answer(Object? message) async {
    if (message is! Map<String, Object?>) return null;
    if (!message.containsKey('method')) return null;
    final method = message['method'];
    final id = message['id'];
    final params = message['params'];
    final idFits = id is int || id is String;
    final wellFormed =
        message['jsonrpc'] == '2.0' &&
        method is String &&
        params is Map<String, Object?>?;
    final notification =
        !message.containsKey('id') ||
        (!idFits && method is String && method.startsWith('notifications/'));
    if (notification) {
      if (wellFormed && method == 'notifications/initialized') _ready = true;
      return null;
    }
    if (_loneSurrogate(message)) {
      return _reply(
        idFits && !_loneSurrogate(id) ? id : null,
        const _Refusal(-32700, 'Parse error'),
      );
    }
    if (!wellFormed || !idFits) {
      return _reply(
        idFits ? id : null,
        const _Refusal(-32600, 'Invalid request'),
      );
    }
    return _reply(id, await _handle(method, params));
  }

  Map<String, Object?> _reply(Object? id, Object outcome) => {
    'jsonrpc': '2.0',
    'id': id,
    if (outcome case final _Refusal refusal)
      'error': refusal.map
    else
      'result': outcome,
  };

  /// The result of a request, or its [_Refusal].
  Future<Object> _handle(String method, Map<String, Object?>? params) async {
    if (!_validParams(method, params)) return _badParams;
    if (method == 'initialize') return _initialize(params!);
    if (!_checked.contains(method)) {
      return _Refusal(-32601, 'Method not found', method);
    }
    if (method == 'ping') return const <String, Object?>{};
    if (!_ready) {
      return const _Refusal(
        -32602,
        'Received request before initialization was complete',
        '',
      );
    }
    switch (method) {
      case 'tools/list':
        return {'tools': mcpTools};
      case 'tools/call':
        return await _call(
          params!['name']! as String,
          params['arguments'] as Map<String, Object?>? ?? const {},
        );
      case 'resources/list':
        return {'resources': <Object>[]};
      case 'prompts/list':
        return {'prompts': <Object>[]};
      case 'resources/templates/list':
        return {'resourceTemplates': <Object>[]};
      case 'resources/read':
        final uri = params!['uri']! as String;
        return _Refusal(-32602, 'Unknown resource: $uri', {'uri': uri});
      default:
        return _Refusal(-32602, 'Unknown prompt: ${params!['name']}');
    }
  }

  Map<String, Object?> _initialize(Map<String, Object?> params) {
    _ready = true;
    final asked = params['protocolVersion']! as String;
    const still = {'listChanged': false};
    return {
      'capabilities': {
        'prompts': still,
        'resources': {'listChanged': false, 'subscribe': false},
        'tools': still,
      },
      'protocolVersion': _versions.contains(asked) ? asked : _versions.last,
      'serverInfo': {'name': 'leetcode-guard', 'version': ''},
    };
  }

  Future<Map<String, Object?>> _call(
    String name,
    Map<String, Object?> arguments,
  ) async {
    if (!mcpTools.any((tool) => tool['name'] == name)) {
      return _failed('Unknown tool: $name');
    }
    var limit = suggestionCount;
    if (name == 'get_suggested_problems' && arguments.containsKey('limit')) {
      final (number, refused) = _limit(arguments['limit']);
      if (refused case (final type, final message)) {
        return _failed(
          'Error executing tool $name: 1 validation error for '
          '${name}Arguments\nlimit\n  $message [type=$type]\n'
          '    For further information visit '
          'https://errors.pydantic.dev/2.13/v/$type',
        );
      }
      limit = number;
    }
    try {
      return await _run(name, limit);
    } on Object catch (error, trace) {
      guardLog('mcp tool $name failed: $error\n$trace');
      return _failed('Error executing tool $name: $error');
    }
  }

  Future<Map<String, Object?>> _run(String name, int limit) async {
    final now = _clock();
    final key = _key();
    if (name == 'get_flagged') {
      final report = loadReport(
        _files,
        key: key,
        now: now,
        cleared: reviewedSlugs(_files.coachSessions),
      );
      return _answered(report, [report]);
    }
    final snapshot = await gatherStatus(
      files: _files,
      paths: _paths,
      key: key,
      now: now,
      limit: limit,
    );
    if (name == 'get_suggested_problems') {
      final rows = snapshotMap(snapshot)['suggestions']! as List<Object?>;
      // One block for each row; an empty list is one block of its own.
      return _answered({'result': rows}, rows.isEmpty ? [rows] : rows);
    }
    final map = switch (name) {
      'get_status' => {...snapshotMap(snapshot), 'unit': _unit(snapshot.unit)},
      'get_credits' => _credits(snapshot),
      _ => _explanation(snapshot),
    };
    return _answered(map, [map]);
  }
}

Map<String, Object?> _unit(UnitStatus unit) => {
  ...unitMap(unit),
  'lead_reason': leadReason(unit),
};

Map<String, Object?> _credits(StatusSnapshot snapshot) {
  final StatusSnapshot(:balance, :debt, :verdict, :unit) = snapshot;
  return {
    'credits': balance.credits,
    'charged': balance.charged,
    'available': balance.available,
    'today_cost': snapshot.cost,
    'surcharge': snapshot.surcharge,
    'debt_outstanding': debt.outstanding,
    'missed_days': debt.missedDays,
    'needed': verdict.needed,
    'locked': verdict.locked,
    'integrity_ok': balance.integrityOk,
    'theory_credits': unit.creditsTotal,
    'theory_credits_today': unit.creditsToday,
    'solve_credits': balance.credits - unit.creditsTotal,
  };
}

Map<String, Object?> _explanation(StatusSnapshot snapshot) {
  final StatusSnapshot(:verdict, :balance, :pool) = snapshot;
  return {
    ..._unit(snapshot.unit),
    'day': snapshot.day,
    'weekday': snapshot.weekday,
    'cost': snapshot.cost,
    'state': verdict.state,
    'locked': verdict.locked,
    'reason': verdict.reason,
    'needed': verdict.needed,
    'charged_today': verdict.chargedToday,
    'clock_trusted': snapshot.clockTrusted,
    'integrity_ok': balance.integrityOk,
    'tampered': balance.tampered,
    'discounted': balance.discounted,
    'unparsable': balance.unparsable,
    'auth_present': pool.authPresent,
    'auth_note': pool.authNote,
    'pool_source': pool.source,
    'pool_notes': pool.notes,
  };
}

/// Serves one client until [input] ends; [out] takes each reply line.
///
/// The key and the clock are asked anew for every tool call, as the files are
/// read anew. Returns the exit code.
Future<int> serveMcp(
  GuardFiles files, {
  required OrderPaths paths,
  required HmacKey? Function() key,
  required DateTime Function() clock,
  required Stream<List<int>> input,
  required void Function(String line) out,
}) async {
  final session = _Session(files, paths, key, clock);
  // Cut into lines byte by byte, so a byte order mark is still seen.
  final lines = input.transform(latin1.decoder).transform(const LineSplitter());
  await for (final line in lines) {
    // Python finds no JSON behind a byte order mark; Dart would drop it.
    if (line.startsWith('\xef\xbb\xbf')) continue;
    final Object? message;
    try {
      message = jsonDecode(
        utf8.decode(latin1.encode(line), allowMalformed: true),
      );
    } on FormatException catch (error) {
      guardLog('mcp: a line is not JSON: $error');
      continue;
    }
    final reply = await session.answer(message);
    if (reply != null) out(jsonEncode(reply));
  }
  return 0;
}
