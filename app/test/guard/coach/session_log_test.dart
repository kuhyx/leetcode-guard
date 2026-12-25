import 'dart:io';

import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

final List<Json> _rows = golden('coach_session_log').cast<Json>();

Iterable<Json> _of(String kind) => _rows.where((row) => row['kind'] == kind);

final _now = DateTime(2026, 12, 25, 10, 30, 7, 123, 456);

void main() {
  late GuardFiles files;
  late String path;
  setUp(() {
    catchLog();
    files = tempHome();
    path = '${files.home}/logs/deep/x.jsonl';
  });

  SessionLogs logs([Map<String, String> environment = const {}]) =>
      SessionLogs.read(files, environment, () => _now);

  test('the names and the slugs are those of Python', () {
    expect(sessionEvents.toList()..sort(), _of('names').single['events']);
    for (final row in _of('slug')) {
      expect(problemSlug('${row['problem']}'), row['slug'], reason: '$row');
    }
  });

  test('a line is written as Python writes it', () {
    final stamp = isoLocal(DateTime(2026, 12, 25, 10, 30, 7));
    for (final row in _of('append')) {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
      final cluster = row['cluster'] as String?;
      final log = logs({clusterVariable: ?cluster});
      void write() =>
          log.append(path, '${row['event']}', row['fields']! as Json);
      if (row['error'] case final String error) {
        expect(
          write,
          throwsA(
            isA<ArgumentError>().having((e) => e.message, 'message', error),
          ),
        );
        continue;
      }
      write();
      final line = '${row['line']}'.replaceAll(
        '"ts": "STAMP"',
        '"ts": "$stamp"',
      );
      expect(file.readAsStringSync(), line, reason: '$row');
      expect(file.statSync().mode & 0x1ff, row['mode']);
    }
  });

  test('a file reads as Python reads it', () {
    for (final row in _of('read')) {
      put(path, '${row['text']}');
      final events = readSession(path);
      expect(events, row['events'], reason: '$row');
      expect(currentSession(events), row['current'], reason: '$row');
      expect(hasCode(path), row['code'], reason: '$row');
    }
    expect(readSession('${files.home}/none'), isEmpty);
    expect(readSession(files.home), isEmpty);
  });

  test('the environment names the folder, and empty counts as unset', () {
    final usual = logs({sessionsFolderVariable: '', clusterVariable: ''});
    expect(usual.folder, files.coachSessions);
    expect(usual.cluster, isNull);
    expect(
      usual.path('two-sum'),
      '${files.coachSessions}/2026-12-25-two-sum.jsonl',
    );
    final moved = logs({sessionsFolderVariable: '/tmp/else'});
    expect(
      moved.path('two-sum', day: Day.local(DateTime(2026, 1, 2))),
      '/tmp/else/2026-01-02-two-sum.jsonl',
    );
  });

  test('a running session gets its events appended', () {
    expect(logs({sessionLogVariable: ''}).appendRunning('req'), isFalse);
    expect(File(path).existsSync(), isFalse);
    final log = logs({sessionLogVariable: path});
    expect(log.appendRunning('req'), isTrue);
    expect(log.appendRunning('code'), isTrue);
    expect(readSession(path).map((e) => e['event']), ['req', 'code']);
  });
}
