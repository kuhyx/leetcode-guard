import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/difficulty_backfill.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/postmortem_cli.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('the commands print and run what Python does', () async {
    catchLog();
    for (final row in golden('proj_cli')) {
      switch (row as Map<String, dynamic>) {
        case {
          'backfill': [
            final int credited,
            final int unknown,
            [
              final int resolved,
              final int fetched,
              final int already,
              final int failed,
              final int deferred,
              final int backedOff,
            ],
          ],
          'lines': final List<dynamic> lines,
        }:
          final result = (
            resolved: resolved,
            fetched: fetched,
            already: already,
            failed: failed,
            deferred: deferred,
            backedOff: backedOff,
          );
          expect(backfillLines(credited, result, unknown), lines);
        case {'env': final Map<String, dynamic> env}:
          final command = tutorCommand('arrays', {
            'HOME': '/home/someone',
            ...env.cast<String, String>(),
          });
          expect(command.argv, row['argv']);
          expect(command.cwd, row['cwd']);
        case {'run': [final String out, final String err, final int status]}:
          const script = r'printf %s "$1"; printf %s "$2" >&2; exit "$3"';
          final answer = await runTutor([
            '/bin/sh',
            '-c',
            script,
            'sh',
            out,
            err,
            '$status',
          ], '/');
          expect(answer.code, row['code']);
          expect(answer.output, row['output']);
      }
    }
  });

  test('without a given environment the real one is read', () {
    expect(tutorCommand('arrays').argv[4], 'arrays');
  });

  test('a tutor that cannot start or does not answer fails', () async {
    final log = catchLog();
    final missing = await runTutor(['/no/such/tutor'], '/');
    expect(missing.code, 1);
    expect(missing.output, startsWith('failed: the tutor did not answer: '));
    final slow = await runTutor(
      ['/bin/sh', '-c', 'exec sleep 5'],
      '/',
      timeout: const Duration(milliseconds: 100),
    );
    expect(slow.code, 1);
    expect(log, hasLength(2));
  });

  test('backfill prices the credited problems and leaves the ledger', () async {
    catchLog();
    final home = tempHome();
    put('${home.home}/key', 'secret');
    final ledger = Ledger(keyReadable: true)
      ..append([
        for (final slug in ['two-sum', 'odd-one'])
          LedgerEntry(
            id: 'credit:$slug',
            kind: Kind.credit,
            day: '2026-12-24',
            createdAt: '2026-12-24T10:00:00+01:00',
            amount: 1,
            detail: {'title_slug': slug},
          ).sign(goldenKey),
      ]);
    Directory(File(home.ledger).parent.path).createSync(recursive: true);
    expect(ledger.save(home.ledger), isTrue);
    final before = File(home.ledger).readAsStringSync();
    final said = <String>[];
    final code = await cmdBackfillDifficulty(
      files: home,
      now: goldenNow,
      maxFetch: 1,
      say: said.add,
      keyPath: '${home.home}/key',
      post: (query, variables) async => const Answer(
        data: {
          'question': {'difficulty': 'Hard'},
        },
      ),
    );
    expect(code, 0);
    expect(
      said,
      backfillLines(2, (
        resolved: 1,
        fetched: 1,
        already: 0,
        failed: 0,
        deferred: 1,
        backedOff: 0,
      ), 1),
    );
    expect(trustedLevels(Ledger.load(home.difficulty, goldenKey)), {
      'odd-one': 'Hard',
    });
    expect(File(home.ledger).readAsStringSync(), before);
  });

  test('a backfill with nothing to do asks no one', () async {
    catchLog();
    final home = tempHome();
    final said = <String>[];
    await cmdBackfillDifficulty(
      files: home,
      now: goldenNow,
      maxFetch: 1,
      say: said.add,
      keyPath: '${home.home}/key',
    );
    expect(said.last, 'unknown    0 (counted as Easy until resolved)');
  });

  test('the dry run signs the request and relays the answer', () async {
    catchLog();
    final home = tempHome();
    put('${home.home}/key', 'secret');
    final said = <String>[];
    Future<int> run(Curriculum? curriculum, String unit) => cmdPostmortemDryRun(
      unit,
      files: home,
      curriculum: curriculum,
      now: goldenNow,
      say: said.add,
      keyPath: '${home.home}/key',
      environment: {'HOME': home.home},
      runner: (argv, cwd) async => (code: 75, output: 'pending ${argv[4]}'),
    );
    // The signed pool and curriculum of the unit goldens.
    final parts = golden('theory').cast<Map<String, dynamic>>();
    Map<String, String> filesAt(int at) =>
        ({...parts[at], ...parts[at + 1]}['files'] as Map)
            .cast<String, String>();
    final files = [for (var at = 0; at < parts.length; at += 5) filesAt(at)]
        .firstWhere((files) {
          put(home.pool, files['pool_cache']!);
          return ProblemPool.load(home.pool, goldenKey)?.verified ?? false;
        });
    put(home.data('curriculum.json'), files['curriculum']!);
    put(home.ledger, files['guard_ledger']!);
    put(home.pool, files['pool_cache']!);
    final curriculum = Curriculum.load(home.data('curriculum.json'));
    const unit = 'arrays';
    expect(await run(curriculum, unit), 75);
    expect(said.last, 'pending $unit');
    expect(File(home.postmortemPreview).existsSync(), isTrue);
    expect(await run(null, unit), exitRefused);
    expect(await run(curriculum, 'gone'), exitRefused);
    expect(
      said.last,
      'refused: gone has no tutor theory or the pool is not signed',
    );
  });
}
