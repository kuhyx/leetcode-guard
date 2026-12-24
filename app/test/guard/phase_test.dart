import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/phase.dart';
import 'package:leetcode_guard/guard/phase_file.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

/// [state] as Python lists its fields.
List<Object?>? fields(PhaseState? state) => state == null
    ? null
    : [
        state.unit,
        state.phase.name,
        state.subject,
        state.modules,
        state.solved,
        state.total,
        state.doneAt,
      ];

void main() {
  final today = Day(2026, 12, 24);

  test('finds and writes the phase that Python does', () {
    catchLog();
    for (final (index, row) in golden('phase').indexed) {
      final answer = row as Map<String, dynamic>;
      final home = tempHome();
      String path(String name) => switch (name) {
        'ledger' => home.ledger,
        'pool_cache' => home.pool,
        'theory_phase' => home.phase,
        'module_state' => '${home.tutor}/module_state.json',
        _ => '${home.home}/$name.json',
      };
      (answer['files'] as Map<String, dynamic>).forEach(
        (name, text) => put(path(name), text as String),
      );
      final state = gatherPhase(
        ledger: Ledger.load(path('ledger'), goldenKey),
        curriculum: Curriculum.load(path('curriculum')),
        pool: ProblemPool.load(path('pool_cache'), goldenKey),
        tutor: TutorFiles(home.tutor, goldenKey),
      );
      final file = PhaseFile(path('theory_phase'), goldenKey);
      expect(fields(state), answer['state'], reason: 'case $index');
      expect(fields(file.read()), answer['before'], reason: 'case $index');
      if (state == null) continue;
      expect(file.since(state), answer['since'], reason: 'case $index');
      final before = File(file.path).existsSync()
          ? File(file.path).readAsStringSync()
          : null;
      final wrote = file.write(state, day: today, now: goldenNow);
      final after = File(file.path).readAsStringSync();
      expect(after, answer['after'], reason: 'case $index');
      expect(wrote, after != before, reason: 'case $index');
    }
  });

  test('a phase that cannot be signed or written leaves the old file', () {
    final log = catchLog();
    final path = '${tempHome().home}/phase.json';
    put(path, '{}');
    const state = PhaseState();
    expect(
      PhaseFile(path, null).write(state, day: today, now: goldenNow),
      isFalse,
    );
    expect(File(path).readAsStringSync(), '{}');
    expect(log.last, contains('not rewritten'));
    expect(
      PhaseFile('$path/x', goldenKey).write(state, day: today, now: goldenNow),
      isFalse,
    );
    expect(log.last, startsWith('cannot write'));
  });

  test('no curriculum: the phase cannot be decided', () {
    final log = catchLog();
    final state = gatherPhase(
      ledger: Ledger(keyReadable: true),
      curriculum: null,
      pool: null,
      tutor: const TutorFiles('/none', null),
    );
    expect(state, isNull);
    expect(log.single, startsWith('no curriculum'));
  });

  test('a tutor file that is no plain, small, readable text is refused', () {
    final log = catchLog();
    final folder = tempHome().home;
    final tutor = TutorFiles(folder, goldenKey);
    expect(tutor.signedRows('none.json'), isNull);
    Directory('$folder/folder.json').createSync();
    expect(tutor.readBytes('folder.json'), isNull);
    File('$folder/big.json').openSync(mode: FileMode.write)
      ..truncateSync(TutorFiles.maxBytes + 1)
      ..closeSync();
    expect(tutor.readBytes('big.json'), isNull);
    expect(log.last, contains('larger'));
    put('$folder/locked.json', '{}');
    Process.runSync('chmod', ['000', '$folder/locked.json']);
    expect(tutor.readBytes('locked.json'), isNull);
    expect(log.last, startsWith('cannot read'));
    File('$folder/bytes.json').writeAsBytesSync([0xff, 0xfe]);
    expect(tutor.readJson('bytes.json'), isNull);
    put('$folder/text.json', '{');
    expect(tutor.readJson('text.json'), isNull);
    expect(TutorFiles(folder, null).signedRows('text.json'), isNull);
    final said = <String>[];
    log.clear();
    expect(tutor.signedRows('text.json', log: said.add), isNull);
    expect(said, hasLength(2));
    expect(log, isEmpty);
  });

  test('minutes that are not signed are left out, the rest count', () {
    final log = catchLog();
    final folder = tempHome().home;
    final row = <String, Object?>{'kind': 'credit', 'at': 1.0};
    final good = {...row, 'hmac': goldenKey.sign(row)};
    put('$folder/ledger.json', {
      'entries': [good, row, 7],
    });
    final tutor = TutorFiles(folder, goldenKey);
    expect(tutor.signedRows('ledger.json'), [good]);
    expect(log.single, contains('2 unverified rows ignored'));
  });

  group('the problem list', () {
    const two = Problem(
      slug: 'two-sum',
      difficulty: 'Easy',
      acceptance: 58.262634299625205,
      number: '1',
      title: 'Two Sum',
      topics: ['array'],
    );

    test('is written signed and reads back', () {
      final log = catchLog();
      final path = '${tempHome().home}/pool.json';
      const pool = ProblemPool(problems: [two], fetchedAt: 5, complete: true);
      expect(pool.save(path, goldenKey), isTrue);
      final read = ProblemPool.load(path, goldenKey)!;
      expect(read.verified, isTrue);
      expect(read.problems.single.toJson(), two.toJson());
      expect(log, isEmpty);
      expect(pool.save(path, null), isTrue);
      expect(ProblemPool.load(path, goldenKey)!.verified, isFalse);
      expect(pool.save('$path/x', goldenKey), isFalse);
      expect(log.last, startsWith('could not write'));
    });

    test('is fetched again when old, incomplete or not signed', () {
      ProblemPool pool({bool complete = true, bool verified = true}) =>
          ProblemPool(
            problems: const [],
            fetchedAt: 100,
            complete: complete,
            verified: verified,
          );
      expect(pool().isCurrent(now: 5000, ttl: 9000), isTrue);
      expect(pool().isCurrent(now: 9100, ttl: 9000), isFalse);
      expect(pool().isCurrent(now: 99, ttl: 9000), isFalse);
      expect(pool(verified: false).isCurrent(now: 101, ttl: 9000), isFalse);
      expect(pool(complete: false).isCurrent(now: 3699, ttl: 9000), isTrue);
      expect(pool(complete: false).isCurrent(now: 3700, ttl: 9000), isFalse);
    });

    test('a long title is cut to one line', () {
      final read = Problem.parse({
        ...two.toJson(),
        'title': 'a \n${'b' * 200}',
      });
      expect(read!.title, 'a ${'b' * 117}\u2026');
    });
  });

  test('numbers are written as Python writes them', () {
    expect(
      canonicalJson([
        1e16,
        1.5e-5,
        0.0001,
        123456789012345.6,
        -0.0,
        1.0,
        1e300,
      ]),
      '[1e+16,1.5e-05,0.0001,123456789012345.6,-0.0,1.0,1e+300]',
    );
    expect(
      indentedJson({'a': <Object?>[], 'b': <String, Object?>{}}),
      '{\n  "a": [],\n  "b": {}\n}',
    );
    expect(jsonDecode(plainJson({'b': 1, 'a': null})), {'b': 1, 'a': null});
  });
}
