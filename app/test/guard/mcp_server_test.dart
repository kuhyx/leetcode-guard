import 'dart:convert';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/mcp_server.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'status2_home.dart';

Future<List<String>> _serve(
  GuardFiles home,
  List<String> lines, {
  required DateTime Function() clock,
  HmacKey? key,
}) async {
  final replies = <String>[];
  final code = await serveMcp(
    home,
    paths: pathsOf(home),
    key: () => key,
    clock: clock,
    input: Stream.value(utf8.encode([for (final l in lines) '$l\n'].join())),
    out: replies.add,
  );
  expect(code, 0);
  return replies;
}

/// [text] with its times, which the golden's machine wrote in its own zone, in
/// the zone of this one. A tool's text block holds them behind backslashes.
String _here(String text) => text.replaceAllMapped(
  RegExp(r'(generated_at|accepted_at)(\\?":\\?")([^"\\]+)'),
  (found) => '${found[1]}${found[2]}${isoLocal(DateTime.parse(found[3]!))}',
);

void main() {
  for (final name in ['status2_mcp_protocol', 'status2_mcp_tools']) {
    test('the replies are the ones of the Python server: $name', () async {
      catchLog();
      final rows = golden(name).cast<Map<String, dynamic>>();
      expect(rows, isNotEmpty);
      for (final (index, row) in rows.indexed) {
        final home = homeOf(row);
        final asked = (row['in'] as List).cast<String>();
        final replies = await _serve(
          home,
          asked,
          clock: () => momentOf(row),
          key: row['signed'] as bool ? goldenKey : null,
        );
        final python = (row['out'] as List).cast<String>();
        for (final (at, expected) in python.indexed) {
          expect(
            replies[at].replaceAll(home.home, '<home>'),
            _here(expected),
            reason: 'session $index, reply $at',
          );
        }
        expect(replies, hasLength(python.length), reason: 'session $index');
      }
    });
  }

  test('a tool that fails answers with the error and is logged', () async {
    final log = catchLog();
    final replies = await _serve(tempHome(), [
      '{"jsonrpc":"2.0","method":"notifications/initialized"}',
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {'name': 'get_credits'},
      }),
    ], clock: () => throw const FormatException('no clock'));
    expect(jsonDecode(replies.single), {
      'jsonrpc': '2.0',
      'id': 1,
      'result': {
        'content': [
          {
            'text':
                'Error executing tool get_credits: FormatException: no clock',
            'type': 'text',
          },
        ],
        'isError': true,
      },
    });
    expect(log.single, startsWith('mcp tool get_credits failed'));
  });
}
