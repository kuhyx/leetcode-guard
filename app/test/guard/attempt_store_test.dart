import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/attempt_model.dart';
import 'package:leetcode_guard/guard/attempt_store.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// Python that takes the lock its own attempt store takes, says so and waits.
const _hold = '''
import sys
from leetcode_guard import _attempt_paths
from leetcode_guard._attempt_lock import LockTiming, exclusive
path = _attempt_paths.ATTEMPTS_FILE
with exclusive(path.with_name(path.name + ".lock"), LockTiming()) as held:
    print(held, flush=True)
    sys.stdin.readline()
''';

Future<void> _noWait(Duration _) async {}

DateTime _at(num seconds) =>
    DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round());

/// Noon UTC on 2026-12-24.
final DateTime _noon = _at(1798113600);

Future<Object> _apply(AttemptStore store, Map<String, Object?> op) async {
  final now = _at(op['now']! as num);
  switch (op) {
    case {'op': 'beat', 'slug': final String slug, 'tab': final String tab}:
      return (await store.addBeat(slug, tab, now: now)).name;
    case {'op': 'merge', 'rows': final List<Object?> rows}:
      return await store.mergeSubmissions([
        for (final row in rows.cast<List<Object?>>())
          if (row case [
            final String id,
            final String slug,
            final String status,
            final int at,
          ])
            (id: id, slug: slug, status: status, at: at),
      ], now: now);
    case {'slug': final String slug, 'theory': final String theory}:
      Future<bool> snapshot() =>
          store.snapshotTheory('2026-12-24', slug, theory, now: now);
      if (!theoryValues.contains(theory)) {
        await expectLater(snapshot(), throwsArgumentError);
        return 'raised';
      }
      return await snapshot();
    default:
      fail('unknown op $op');
  }
}

void main() {
  test('writes and answers are as in Python', () async {
    catchLog();
    for (final row in golden('attempt_store').cast<Map<String, Object?>>()) {
      final store = AttemptStore.of(tempHome());
      final path = store.path;
      final start = row['start'] as String?;
      if (start != null) put(path, start);
      // Bytes: decoding would drop a byte order mark.
      List<int>? bytes(String path) =>
          File(path).existsSync() ? File(path).readAsBytesSync() : null;
      List<int>? wanted(Object? text) =>
          text is String ? utf8.encode(text) : null;
      expect(
        plainJson(attemptsDocument(store.load())),
        row['loaded'],
        reason: start,
      );
      for (final step in (row['steps']! as List).cast<Map<String, Object?>>()) {
        final ask = step['ask']! as Map<String, Object?>;
        final reason = '$start $ask';
        expect(await _apply(store, ask), step['out'], reason: reason);
        expect(bytes(path), wanted(step['file']), reason: reason);
        expect(bytes('$path.corrupt'), wanted(step['aside']), reason: reason);
      }
    }
  });

  test('the file is only for its owner', () async {
    final store = AttemptStore.of(tempHome());
    await store.addBeat('two-sum', 'editorial', now: _noon);
    expect(FileStat.statSync(store.path).modeString(), 'rw-------');
  });

  test('a folder in the way is set aside', () async {
    final store = AttemptStore.of(tempHome());
    Directory(store.path).createSync(recursive: true);
    final log = catchLog();
    expect(store.load(), isEmpty);
    expect(
      await store.addBeat('a', 'editorial', now: _noon),
      WriteOutcome.written,
    );
    expect(Directory('${store.path}.corrupt').existsSync(), isTrue);
    expect(store.load().keys, ['2026-12-24|a']);
    expect(log, contains(contains('is corrupt')));
  });

  test('a bad file that cannot be set aside is overwritten', () async {
    final store = AttemptStore.of(tempHome());
    put(store.path, '{');
    put('${store.path}.corrupt/in the way', '');
    final log = catchLog();
    expect(
      await store.addBeat('a', 'editorial', now: _noon),
      WriteOutcome.written,
    );
    expect(store.load(), hasLength(1));
    expect(log, contains(startsWith('could not set')));
  });

  test('a write that fails is reported', () async {
    final store = AttemptStore.of(tempHome());
    // Something that cannot be removed where the temporary file goes.
    Directory('${store.path}.$pid.tmp').createSync(recursive: true);
    final log = catchLog();
    expect(
      await store.addBeat('a', 'editorial', now: _noon),
      WriteOutcome.failed,
    );
    expect(File(store.path).existsSync(), isFalse);
    expect(log.single, startsWith('could not write'));
  });

  test('while Python holds the lock every write is skipped', () async {
    final files = tempHome();
    final python = await Process.start(
      'python3',
      ['-c', _hold],
      environment: {'HOME': files.home, 'PYTHONPATH': '..'},
    );
    addTearDown(python.kill);
    final said = await python.stdout.transform(utf8.decoder).first;
    expect(said.trim(), 'True');
    final store = AttemptStore.of(
      files,
      timing: const LockTiming(sleep: _noWait),
    );
    final log = catchLog();
    expect(
      await store.addBeat('a', 'editorial', now: _noon),
      WriteOutcome.failed,
    );
    expect(
      await store.mergeSubmissions([
        (id: '1', slug: 'a', status: 'Accepted', at: 1798113600),
      ], now: _noon),
      0,
    );
    expect(
      await store.snapshotTheory('2026-12-24', 'a', 'done', now: _noon),
      isFalse,
    );
    expect(File(store.path).existsSync(), isFalse);
    expect(log, everyElement(contains('not obtained in time')));
    python.stdin.writeln();
    await python.exitCode;
    expect(
      await store.addBeat('a', 'editorial', now: _noon),
      WriteOutcome.written,
    );
  });
}
