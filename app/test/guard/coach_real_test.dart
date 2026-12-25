import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach_real.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// The day the golden answers were made on.
DateTime today() => DateTime(2026, 12, 24, 23, 59);

void main() {
  late String clusters;
  final words = golden('coach_words').cast<Json>().single;

  setUp(() {
    clusters = '${tempHome().home}/clusters.json';
    put(clusters, words['file']!);
  });

  test('progress and re-tests are what the coach answers', () {
    catchLog();
    final coach = realCoach(clusters, today);
    for (final (index, row) in golden('coach_real').cast<Json>().indexed) {
      final folder = tempHome().coachSessions;
      Directory(folder).createSync(recursive: true);
      for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
        File('$folder/$key')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(base64Decode(value! as String));
      }
      expect(
        jsonEncode(coach.clusterProgress(folder)),
        jsonEncode(row['progress']),
        reason: 'row $index',
      );
      expect(
        jsonEncode(coach.dueRetests(folder)),
        jsonEncode(row['due']),
        reason: 'row $index',
      );
    }
  });

  test('clusters, commands and the method are the same words', () {
    final coach = realCoach(clusters, today);
    expect(jsonEncode(coach.loadClusters()), jsonEncode(words['listed']));
    expect(
      jsonEncode([coach.howTo(null), coach.howTo('two-pointers')]),
      jsonEncode(words['how_to']),
    );
    expect(coach.retestCommand('3sum'), words['retest']);
  });

  test('DOCS-how-to.md quotes the same words', () {
    final doc = File('../coach/DOCS-how-to.md').readAsStringSync();
    final words = realCoach(clusters, today).howTo(null);
    for (final row in (words['commands']! as List).cast<Json>()) {
      expect(doc, contains("- `${row['command']}` - ${row['meaning']}\n"));
    }
    for (final (index, row) in (words['steps']! as List).cast<Json>().indexed) {
      expect(
        doc,
        contains("${index + 1}. **${row['name']}** - ${row['text']}\n"),
      );
    }
    expect(doc, contains(words['next_note']));
  });

  test('a file that is torn or no text costs only itself', () {
    final folder = tempHome().coachSessions;
    put('$folder/2026-12-01-torn.jsonl', '{"event": "code"}\n{"event": "po');
    put('$folder/2026-12-01-whole.jsonl', '{"event": "review"}');
    File('$folder/2026-12-01-odd.jsonl').writeAsBytesSync([0xff]);
    final log = catchLog();
    final due = realCoach(clusters, today).dueRetests(folder);
    expect(due.single['slug'], 'whole');
    expect(log, hasLength(2));
    expect(log.join(), allOf(contains('unreadable'), contains('not JSON')));
  });

  test('without its cluster file the coach throws', () {
    final coach = realCoach('$clusters.none', today);
    expect(coach.loadClusters, throwsA(isA<FileSystemException>()));
  });
}
