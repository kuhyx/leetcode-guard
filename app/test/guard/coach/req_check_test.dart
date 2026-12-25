import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

// The real toolbox, as the golden of `toolbox.dart` keeps it.
Toolbox realBox() {
  final row = golden('coach_toolbox').first as Map<String, dynamic>;
  final path = '${tempHome().home}/toolbox.json';
  File(path).writeAsStringSync(row['file'] as String);
  return loadToolboxSafe(path);
}

Exception failure(String kind) => switch (kind) {
  'timeout' => TimeoutException('late'),
  'overflow' => const FormatException('too big'),
  _ => const SocketException('refused'),
};

void main() {
  test('answers are read as Python reads them', () {
    final log = catchLog();
    final box = realBox();
    for (final row in golden('coach_extract').cast<Map<String, dynamic>>()) {
      final text = row['text'] as String;
      final found = extractJson(text);
      expect(
        found == null ? null : (found.keys.toList()..sort()),
        row['keys'],
        reason: text,
      );
      final got = parseVerdict(found, box.properties);
      expect(
        got == null ? null : [got.verdict, got.missing],
        row['verdict'],
        reason: text,
      );
    }
    expect(log, isNotEmpty);
  });

  test('who is asked, with what, and what comes of it', () async {
    final log = catchLog();
    final box = realBox();
    final rows = golden('coach_req_check').cast<Map<String, dynamic>>();
    final texts = rows.first;
    expect(haikuArgs, texts['args']);
    expect(checkSystem, texts['check_system']);
    expect(codeSystem, texts['code_system']);
    expect(checkSchema, texts['check_schema']);
    expect(codeSchema, texts['code_schema']);
    for (final row in rows.skip(1)) {
      final seen = <Object?>[];
      final structured = row['structured'] as String?;
      final models = Models(
        claude: (args, prompt, {required timeout}) async {
          seen.add(['claude', args, prompt, timeout.inSeconds]);
          return (row['haiku'] as Map<String, dynamic>).cast<String, Object?>();
        },
        limitHit: (_) => row['limit'] as bool,
        free: (messages, {required timeout}) async {
          seen.add(['free', messages, timeout.inSeconds]);
          final local = row['local'] as String;
          if (row['fails'] as bool) throw failure(local);
          return (text: local, via: 'omniroute');
        },
        model: structured == null
            ? null
            : (system, prompt, schema) async {
                seen.add(['model', system, prompt, schema]);
                if (structured == 'raise') throw StateError('no');
                return extractJson(structured);
              },
      );
      final Object out;
      if (row['kind'] == 'code') {
        out = await looksLikeCode(models, 'x = 1 ?\n');
      } else {
        final got = await checkReq(
          models,
          ' Zadanie é\x1c\n',
          '\u00a0req: a\ufeff\n',
          row['kind'] == 'nobox' ? const Toolbox() : box,
        );
        out = [got.verdict, got.missing, got.via];
      }
      expect(out, row['out'], reason: '$row');
      expect(seen, row['seen'], reason: '$row');
    }
    expect(log, isNotEmpty);
  });
}
