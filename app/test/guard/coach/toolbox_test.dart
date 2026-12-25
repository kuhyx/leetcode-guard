import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

List<Object?> typed(Toolbox box) => [
  [
    for (final e in box.entries) [e.name, e.aliases, e.properties],
  ],
  [
    for (final MapEntry(:key, :value) in box.properties.entries) [key, value],
  ],
];

void main() {
  final rows = golden('coach_toolbox').cast<Map<String, dynamic>>();
  late String home;
  setUp(() => home = tempHome().home);
  late String path;
  setUp(() => path = '$home/toolbox.json');

  test('the toolbox file is read as Python reads it', () {
    final log = catchLog();
    for (final row in rows) {
      final bytes = row.containsKey('bytes')
          ? (row['bytes'] as List<dynamic>).cast<int>()
          : utf8.encode(row['file'] as String);
      File(path).writeAsBytesSync(bytes);
      final want = row['box'] as Map<String, dynamic>;
      expect(
        jsonEncode(typed(loadToolboxSafe(path))),
        jsonEncode([want['entries'], want['properties']]),
        reason: '${row['file']}',
      );
    }
    expect(log, isNotEmpty);
    expect(loadToolboxSafe('$home/absent').entries, isEmpty);
  });

  test('the raw load throws', () {
    File(path).writeAsStringSync(rows.first['file'] as String);
    expect(loadToolbox(path)['entries'], isNotEmpty);
    File(path).writeAsStringSync('[1]');
    expect(() => loadToolbox(path), throwsFormatException);
    expect(
      () => loadToolbox('$home/absent'),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('leaked names', () {
    File(path).writeAsStringSync(rows.first['file'] as String);
    final box = loadToolboxSafe(path);
    for (final row in golden('coach_leak').cast<Map<String, dynamic>>()) {
      final reply = row['reply'] as String;
      final allowed = (row['allowed'] as List<dynamic>).cast<String>();
      expect(
        leakedNames(reply, allowed, box),
        row['names'],
        reason: jsonEncode([reply, allowed]),
      );
    }
  });
}
