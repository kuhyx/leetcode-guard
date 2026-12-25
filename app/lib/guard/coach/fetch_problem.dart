/// A LeetCode problem as markdown, and the program that prints it
/// (`leetcode_coach/fetch_problem.py`).
///
/// It asks LeetCode's public address without a login, so a premium problem
/// has no statement here.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/command_line.dart';
import 'package:leetcode_guard/guard/coach/html_text.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

const _query = r'''

query q($s: String!) {
  question(titleSlug: $s) {
    questionFrontendId title difficulty content isPaidOnly
    codeSnippets { langSlug code }
    topicTags { name }
    hints
  }
}
''';

/// Where problems are asked for.
final problemAddress = Uri.https('leetcode.com', '/graphql');

/// The `question` of a slug; null when LeetCode has none. Throws
/// [FetchFailure] when it could not be asked.
typedef FetchProblem = Future<Json?> Function(String slug);

/// Why a problem could not be fetched, in one line.
class FetchFailure implements Exception {
  /// A failure for the reason [message].
  const new(this.message);

  /// The reason.
  final String message;

  @override
  String toString() => message;
}

/// The slug in [text], a problem's address or the slug itself. Throws
/// [FormatException] for anything else.
String slugFrom(String text) {
  final address = RegExp(r'leetcode\.(?:com|cn)/problems/([a-z0-9-]+)');
  if (address.firstMatch(text)?[1] case final slug?) return slug;
  if (RegExp(r'^[a-z0-9-]+$').hasMatch(text)) return text;
  throw FormatException(
    'not a LeetCode problem URL or slug: ${pythonRepr(text)}',
  );
}

/// Asks [address], or [problemAddress] when null, for [slug]: a
/// [FetchProblem].
Future<Json?> fetchProblem(
  String slug, {
  Uri? address,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final http = HttpClient()..userAgent = 'Mozilla/5.0 (leetcode-coach skill)';
  try {
    final (status, reason, bytes) = await _ask(
      http,
      address ?? problemAddress,
      slug,
    ).timeout(timeout);
    if (status < 200 || status > 299) {
      throw FetchFailure('HTTP Error $status: $reason');
    }
    return _question(utf8.decode(bytes));
  } on TimeoutException {
    throw const FetchFailure('The read operation timed out');
  } on IOException catch (error) {
    throw FetchFailure('<urlopen error ${_reason(error)}>');
  } on FormatException {
    throw const FetchFailure('Expecting value: line 1 column 1 (char 0)');
  } finally {
    http.close(force: true);
  }
}

String _reason(IOException error) => switch (error) {
  SocketException(osError: final cause?) =>
    '[Errno ${cause.errorCode}] ${cause.message}',
  _ => '$error',
};

Future<(int, String, List<int>)> _ask(
  HttpClient http,
  Uri address,
  String slug,
) async {
  final request = await http.postUrl(address);
  final body = utf8.encode(
    plainJson({
      'query': _query,
      'variables': {'s': slug},
    }),
  );
  request
    ..headers.set('Content-Type', 'application/json')
    ..headers.set('Referer', 'https://leetcode.com/problems/$slug/')
    ..contentLength = body.length
    ..add(body);
  final response = await request.close();
  final bytes = [await for (final part in response) ...part];
  return (response.statusCode, response.reasonPhrase, bytes);
}

Json? _question(String body) => switch (jsonDecode(body)) {
  {'data': final Json data} => switch (data['question']) {
    final Json question => question,
    _ => null,
  },
  final Json payload when !payload.containsKey('data') => null,
  _ => throw const FetchFailure('the answer holds no data'),
};

/// Whether [question] has a statement for someone who is not signed in.
bool hasStatement(Json? question) =>
    question != null &&
    question['isPaidOnly'] != true &&
    switch (question['content']) {
      final String text => text.isNotEmpty,
      _ => false,
    };

List<Json> _objects(Object? value) => [
  if (value case final List<Object?> items) ...items.whereType<Json>(),
];

/// [question] as markdown: title, tags, statement, the starter code in [lang]
/// or else in the first language there is, then the site's hints.
String renderProblem(Json question, String lang) {
  final {
    'questionFrontendId': number,
    'title': title,
    'difficulty': difficulty,
  } = question;
  final tags = [for (final tag in _objects(question['topicTags'])) tag['name']];
  final snippets = {
    for (final snippet in _objects(question['codeSnippets']))
      '${snippet['langSlug']}': '${snippet['code']}',
  };
  final chosen = snippets.containsKey(lang) ? lang : snippets.keys.firstOrNull;
  final languages = snippets.keys.join(', ');
  final hints = switch (question['hints']) {
    final List<Object?> hints => hints,
    _ => const <Object?>[],
  };
  return [
    '# $number. $title ($difficulty)',
    'Tags: ${tags.isEmpty ? 'none' : tags.join(', ')}',
    'Languages available: ${languages.isEmpty ? 'none' : languages}',
    '',
    htmlToText(switch (question['content']) {
      final String html => html,
      _ => '',
    }),
    '',
    if (chosen != null) ...[
      '## Starter code ($chosen)',
      '```',
      trimEnd(snippets[chosen]!),
      '```',
    ],
    if (hints.isNotEmpty) ...[
      '',
      '## Site hints (do NOT show to the user unasked)',
      for (final hint in hints) '- $hint',
    ],
  ].join('\n');
}

const _commandLine = CommandLine(
  'fetch_problem.py',
  about: 'Fetch a LeetCode problem statement + starter code as markdown.',
  words: ['problem'],
  options: [(name: '--lang', needed: false, choices: null)],
);

/// Prints the problem [argv] names. Gives 1 for a bad name or no network, and
/// 2 for a problem without a public statement.
Future<int> fetchProblemMain(
  List<String> argv, {
  required StringSink out,
  required StringSink err,
  FetchProblem fetch = fetchProblem,
}) async {
  final Map<String, String> args;
  try {
    args = _commandLine.parse(argv);
  } on CommandExit catch (ending) {
    return ending.report(out, err);
  }
  final String slug;
  final Json? question;
  try {
    slug = slugFrom(args['problem']!);
    question = await fetch(slug);
  } on FormatException catch (error) {
    err.writeln('fetch failed: ${error.message}');
    return 1;
  } on FetchFailure catch (error) {
    err.writeln('fetch failed: $error');
    return 1;
  }
  if (question == null || !hasStatement(question)) {
    err.writeln(
      "problem '$slug' is unknown or premium-only "
      '(no statement without login)',
    );
    return 2;
  }
  out.writeln(renderProblem(question, args['--lang'] ?? 'javascript'));
  return 0;
}
