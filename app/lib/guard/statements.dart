/// Problem statements kept for reading without a network (`_statements.py`).
///
/// Nothing here throws: a failed fetch caches nothing and is reported.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

const _version = 1;

/// One problem's text.
class Statement {
  /// The text of [titleSlug].
  const new({
    required this.titleSlug,
    required this.title,
    required this.difficulty,
    required this.content,
  });

  /// LeetCode's name of the problem in addresses.
  final String titleSlug;

  /// Its title.
  final String title;

  /// Easy, Medium or Hard, or empty.
  final String difficulty;

  /// The HTML as LeetCode serves it, so no parser can lose part of it.
  final String content;
}

/// The outcome of a refresh.
class StatementFetch {
  /// What came back of [attempted] problems.
  const new(this.statements, {required this.attempted, required this.reason});

  /// The texts that could be fetched.
  final List<Statement> statements;

  /// How many were asked for.
  final int attempted;

  /// One line about it.
  final String reason;

  /// Whether every problem was retrieved.
  bool get complete => statements.length == attempted;
}

// Python's `str` of a JSON scalar.
String _text(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  final double number => pythonFloat(number),
  _ => '$value',
};

/// Reads the `question` of an answer; null when it is unusable. A premium
/// problem has no content.
Statement? parseStatement(Object? data) {
  final question = questionOf(data);
  if (question == null) return null;
  final slug = question['titleSlug'];
  final content = question['content'];
  if (slug is! String || slug.isEmpty) return null;
  if (content is! String || content.isEmpty) {
    guardLog(
      'no statement content for $slug -- premium problems return null here, '
      'and they should not be in the suggestion list',
    );
    return null;
  }
  return Statement(
    titleSlug: slug,
    title: _text(question.containsKey('title') ? question['title'] : slug),
    difficulty: _text(
      question.containsKey('difficulty') ? question['difficulty'] : '',
    ),
    content: content,
  );
}

/// Fetches the text of each problem, one request at a time so the client's
/// pacing holds, skipping whatever fails.
Future<StatementFetch> fetchStatements(
  Post post,
  List<Problem> problems,
) async {
  final collected = <Statement>[];
  var failures = 0;
  for (final problem in problems) {
    final answer = await post(statementQuery, slugVariables(problem.slug));
    if (!answer.ok) {
      failures++;
      final transport = answer.transportError ?? '';
      final errors = answer.errors.join('; ');
      final why = transport.isNotEmpty
          ? transport
          : (errors.isNotEmpty ? errors : 'no data');
      guardLog('could not fetch the statement for ${problem.slug}: $why');
      continue;
    }
    final statement = parseStatement(answer.data);
    if (statement == null) {
      failures++;
      continue;
    }
    collected.add(statement);
  }
  final cached = 'cached ${collected.length} statements';
  return StatementFetch(
    collected,
    attempted: problems.length,
    reason: failures == 0 ? cached : '$cached, $failures unavailable',
  );
}

/// Writes the cache; false, with a line in the log, when it cannot.
bool writeStatements(
  String path,
  List<Statement> statements, {
  required double fetchedAt,
}) {
  final text = plainJson({
    'version': _version,
    'fetched_at': fetchedAt,
    'statements': [
      for (final item in statements)
        {
          'titleSlug': item.titleSlug,
          'title': item.title,
          'difficulty': item.difficulty,
          'content': item.content,
        },
    ],
  });
  try {
    File(path).parent.createSync(recursive: true);
    writeAtomically(path, text);
  } on FileSystemException catch (error) {
    guardLog('could not write the statement cache to $path: $error');
    return false;
  }
  return true;
}

/// The cached statements by slug; empty for any kind of damage.
Map<String, Statement> readStatements(String path) {
  final raw = readJsonObject(path);
  if (raw == null) return {};
  // Python holds `True == 1`.
  final version = raw['version'];
  if (version != _version && version != true) {
    guardLog('statement cache at $path has an unusable shape');
    return {};
  }
  final rows = raw['statements'];
  if (rows is! List) {
    guardLog('statement cache at $path has no statements array');
    return {};
  }
  final cached = <String, Statement>{};
  for (final row in rows) {
    final statement = parseStatement(<String, dynamic>{'question': row});
    if (statement == null) {
      guardLog('skipping an unreadable cached statement in $path');
      continue;
    }
    cached[statement.titleSlug] = statement;
  }
  return cached;
}
