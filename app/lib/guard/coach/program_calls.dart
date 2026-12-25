/// `leetcode-coach call <name>`: the coach's rules for another program (tutor),
/// so that there is one coach.
///
/// Both sides write one JSON object per line. The first line on stdin holds
/// the arguments. The last line on stdout is `{"result": ...}` or
/// `{"error": {"kind": ..., "message": ...}}`, with the kind `lookup`, `os`,
/// `value` or `other`. Before it, `check` may write `{"ask": {"system",
/// "prompt", "schema"}}`: the caller asks its own model and writes back
/// `{"answer": {...}}` or `{"error": "why"}`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';
import 'package:leetcode_guard/guard/coach/wiring.dart';
import 'package:leetcode_guard/guard/coach_real.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/shipped.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// Asks the caller's model with what an `ask` line holds.
typedef CallerModel = Future<Object?> Function(Json question);

/// A problem without a public statement.
class NoStatement implements Exception {
  /// The problem [slug].
  const new(this.slug);

  /// Its slug.
  final String slug;

  @override
  String toString() => slug;
}

/// [box] and, after its own, what only [extra] has.
Json mergedToolbox(Json box, Json extra) {
  List<Json> entries(Json data) => [
    ...(data['entries']! as List<Object?>).cast<Json>(),
  ];
  final properties = {...box['properties']! as Json};
  for (final MapEntry(:key, :value) in (extra['properties']! as Json).entries) {
    properties.putIfAbsent(key, () => value);
  }
  final names = {for (final entry in entries(box)) entry['name']};
  return {
    ...box,
    'properties': properties,
    'entries': [
      ...entries(box),
      for (final entry in entries(extra))
        if (!names.contains(entry['name'])) entry,
    ],
  };
}

/// The rules another program can call, by name.
class ProgramCalls {
  /// The rules over the files and seams of this process.
  const new({
    required this.shipped,
    required this.toolbox,
    required this.logs,
    required this.delivery,
    required this.models,
    this.fetch = fetchProblem,
    this.dryRun = false,
  });

  /// The texts and data of this copy.
  final Shipped shipped;

  /// The path of the coach's toolbox.
  final String Function() toolbox;

  /// The session logs.
  final SessionLogs logs;

  /// Brings cards into Anki.
  final CardDelivery delivery;

  /// Who judges a list; the caller's model comes in haiku's place.
  final Models models;

  /// Asks LeetCode for a problem.
  final FetchProblem fetch;

  /// Whether `cards` only checks its cards (a live test).
  final bool dryRun;

  /// The call [name], or null when there is none.
  Future<Object?> Function(Json args, CallerModel ask)? named(String name) =>
      switch (name) {
        'fetch' => (args, _) => _fetch(_text(args, 'problem')),
        'prompt' => (args, _) async => _prompt(_text(args, 'statement')),
        'skill' => (_, _) async => readText('${shipped.coachFolder}/SKILL.md'),
        'check' => _check,
        'leaked' => (args, _) async => leakedNames(
          _text(args, 'reply'),
          strings(args['said'], 'said'),
          _box(args),
        ),
        'toolbox' => (args, _) async => _shown(_box(args)),
        'add' => (args, _) async => _add(args),
        'cards' => (args, _) => _cards(args),
        'log' => (args, _) async => logs.append(
          logs.path(_text(args, 'slug')),
          _text(args, 'event'),
          args['fields']! as Json,
        ),
        'clusters' => (_, _) async => _clusters(),
        'due' => (_, _) async => realCoach(
          shipped.clusters,
          logs.clock,
        ).dueRetests(logs.folder),
        _ => null,
      };

  static String _text(Json args, String name) => switch (args[name]) {
    final String text => text,
    _ => throw FormatException('$name must be a string'),
  };

  Future<Json> _fetch(String problem) async {
    final slug = slugFrom(problem);
    final raw = await fetch(slug);
    if (raw == null || !hasStatement(raw)) throw NoStatement(slug);
    List<Json> list(String name) => [
      if (raw[name] case final List<Object?> items) ...items.whereType<Json>(),
    ];
    final database = list('topicTags').any((tag) => tag['name'] == 'Database');
    return {
      'slug': slug,
      'title': raw['title'],
      'difficulty': '${raw['difficulty']}'.toLowerCase(),
      // Without the starter code and the site's hints.
      'statement_md': pythonStrip(
        renderProblem(raw, 'mysql').split('\n## ').first,
      ),
      'starter': {
        for (final snippet in list('codeSnippets'))
          '${snippet['langSlug']}': snippet['code'],
      },
      'kind': database ? 'sql' : 'algo',
    };
  }

  Object? _prompt(String statement) => LocalCoach.start(
    statement,
    skillFolder: shipped.coachFolder,
    gate: gateDetector,
  ).history.first['content'];

  Json _merged(String own) {
    final box = loadToolboxJson(toolbox());
    if (!File(own).existsSync()) return box;
    return mergedToolbox(box, loadToolboxJson(own));
  }

  /// The coach's toolbox with the caller's own entries. Without a usable file
  /// of the caller it is the coach's alone, so the checks go on.
  Toolbox _box(Json args) {
    final own = _text(args, 'own');
    try {
      return typedToolbox(_merged(own));
    } on Object catch (error) {
      guardLog('toolbox $own is left out: $error');
      return loadToolboxSafe(toolbox());
    }
  }

  static Json _shown(Toolbox box) => {
    'entries': [
      for (final entry in box.entries)
        {
          'name': entry.name,
          'aliases': entry.aliases,
          'properties': entry.properties,
        },
    ],
    'properties': box.properties,
  };

  /// Only the caller's file is written: the coach's is in git, and a changed
  /// one stops the deploy.
  Json _add(Json args) => appendEntry(
    _text(args, 'name'),
    strings(args['aliases'], 'aliases'),
    strings(args['properties'], 'properties'),
    path: _text(args, 'own'),
    load: _merged,
  );

  Future<Json> _check(Json args, CallerModel ask) async {
    final got = await checkReq(
      models.asking(
        (system, prompt, schema) =>
            ask({'system': system, 'prompt': prompt, 'schema': schema}),
      ),
      _text(args, 'statement'),
      _text(args, 'text'),
      _box(args),
    );
    return {'verdict': got.verdict, 'missing': got.missing};
  }

  Future<String> _cards(Json args) async {
    final cards = (args['cards']! as List<Object?>).cast<Json>();
    final problems = cardRules.validate(toolboxSlug, cards);
    if (problems.isNotEmpty) throw FormatException(problems.join('; '));
    if (dryRun) return '${cards.length} cards checked (dry run)';
    return await delivery.deliver(toolboxSlug, cards);
  }

  List<Json> _clusters() {
    final data = loadToolboxJson(shipped.clusters)['clusters']! as Json;
    return [
      for (final MapEntry(key: name, value: rows) in data.entries)
        {
          'name': name,
          'problems': [
            for (final row in (rows! as List<Object?>).cast<Json>())
              row['slug'],
          ],
        },
    ];
  }
}

Json _failure(Object error) => {
  'kind': switch (error) {
    NoStatement() => 'lookup',
    FetchFailure() || IOException() || TimeoutException() => 'os',
    FormatException() || ArgumentError() => 'value',
    _ => 'other',
  },
  'message': switch (error) {
    FormatException(:final message) => message,
    ArgumentError(:final message) => '$message',
    _ => '$error',
  },
};

/// Runs the call that [argv] names, with its lines from [read] and to [out].
/// Gives 0 once the last line is written, also for an error, and 2 for a name
/// that is no call.
Future<int> programCall(
  List<String> argv,
  ProgramCalls calls, {
  required Future<String?> Function() read,
  required StringSink out,
  required StringSink err,
}) async {
  final call = argv.length == 1 ? calls.named(argv.single) : null;
  if (call == null) {
    err.writeln('usage: leetcode-coach call <name>');
    return 2;
  }
  Future<Json> line() async => switch (jsonDecode(await read() ?? 'null')) {
    final Json object => object,
    _ => throw const FormatException('the caller sent no JSON object'),
  };
  Future<Object?> ask(Json question) async {
    out.writeln(jsonEncode({'ask': question}));
    final reply = await line();
    if (reply['error'] case final why?) throw FormatException('$why');
    return reply['answer'];
  }

  try {
    out.writeln(jsonEncode({'result': await call(await line(), ask)}));
  } on Object catch (error) {
    guardLog('call ${argv.single}: $error');
    out.writeln(jsonEncode({'error': _failure(error)}));
  }
  return 0;
}
