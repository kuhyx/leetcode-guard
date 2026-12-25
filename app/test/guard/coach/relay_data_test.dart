import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/relay_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_graders.dart';
import 'package:leetcode_guard/guard/coach/relay_session.dart';
import 'package:leetcode_guard/guard/coach/relay_steps.dart';
import 'package:leetcode_guard/guard/coach/relay_toolbox_grade.dart';
import 'package:leetcode_guard/guard/coach/relay_turns.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';
import 'relay_fakes.dart';

PhaseGateFactory _gates(FakeLog Function(String log) logs) =>
    (log, slug) => PhaseGate(
      log: logs(log),
      toolbox: box,
      source: () async => slug,
      rules: Rules(fakeModels(scripted(const [], []))),
    );

class _Cards implements CardTools {
  new(this.spec);

  final Json spec;

  @override
  List<Json> cardsFor(List<String> names) {
    if (spec['missing'] case final String why) throw FormatException(why);
    return [
      {'front': 'f1', 'back': 'b1'},
      {'front': 'f2', 'back': 'b2'},
    ];
  }

  @override
  List<String> validate(String slug, List<Json> cards) =>
      spec.containsKey('errors') ? strings(spec['errors']) : const [];

  @override
  Future<String> deliver(String slug, List<Json> cards) async {
    if (spec['fail'] case final String why) throw _Failure(why);
    return 'delivered';
  }
}

class _Failure implements Exception {
  const new(this.why);

  final String why;

  @override
  String toString() => why;
}

void main() {
  test('steps', () {
    for (final row in golden('coach_relay_steps').cast<Json>()) {
      final events = (row['events']! as List).cast<Json>();
      final steps = deriveSteps(events);
      expect(
        jsonEncode([for (final s in steps) stepView(s, 'accepted', 7)]),
        jsonEncode(row['views']),
      );
      expect(openStep(steps)?.n, row['open']);
      expect(currentRung(events), row['rung']);
      expect(isRevealed(events), row['revealed']);
    }
    expect(pythonStr(true), 'True');
    expect(pythonStr(false), 'False');
    expect(pythonStr(1.0), '1.0');
    expect(pythonStr(['a', 1]), "['a', 1]");
    expect(pythonStr({'a': null}), "{'a': None}");
    expect(pythonStr(BigInt.two), '2');
  });

  test('a restored session and its pointer', () {
    final home = tempHome();
    final log = '${home.home}/log.jsonl';
    final pointer = '${home.home}/live.json';
    for (final row in golden('coach_relay_session').cast<Json>()) {
      catchLog();
      final events = (row['events']! as List).cast<Json>();
      final file = File(pointer);
      if (file.existsSync()) file.deleteSync();
      if (row['pointer'] case final String text) {
        file.writeAsStringSync(text.replaceAll('LOG', log));
      }
      final got = restoreLive(
        pointer,
        _gates((path) => FakeLog(path, path == log ? events : [])),
      );
      final want = row['restored'] as Json?;
      expect(got == null, want == null, reason: '${row['pointer']}');
      if (got == null || want == null) continue;
      final (session, rev) = got;
      expect(rev, want['rev']);
      expect(jsonEncode(session.chat), jsonEncode(want['chat']));
      expect(session.history, want['history']);
      expect(session.ended, want['ended']);
      expect(session.endReason, want['reason']);
      expect(jsonEncode(session.info()), jsonEncode(want['info']));
      saveLive('${home.home}/sub/out.json', session, rev + 1);
      expect(
        File('${home.home}/sub/out.json')
            .readAsStringSync()
            .replaceAll(log, 'LOG'),
        want['saved'],
      );
      saveLive('${home.home}/sub/bare', session, rev);
    }
    expect(() => gradeLine({'step': null}), throwsFormatException);
    expect(gradeLine({'step': 1.0}).$1, 'grade');
    expect(gradeLine({'step': true, 'feedback': 5}).$2, contains('\n5'));
  });

  test('toolbox grade', () {
    for (final row in golden('coach_relay_toolbox_grade').cast<Json>()) {
      if (row['resolve'] case final Json names) {
        for (final MapEntry(:key, :value) in names.entries) {
          expect(resolveEntry(key, box)?.name, value);
        }
      } else if (row['parts'] case final String name) {
        final made = entryParts(resolveEntry(name, box)!, box);
        expect(made?.map((e) => e.name).toList(), row['made'], reason: name);
      } else {
        expect(gradePicks(strings(row['picks']), keys[row['slug']]!, box), (
          row['grade'],
          row['feedback'],
        ), reason: '$row');
      }
    }
  });

  test('graders', () async {
    final key = keys['two-sum']!;
    for (final row in golden('coach_relay_graders').cast<Json>()) {
      catchLog();
      if (row['step'] case final int step when row.containsKey('calls')) {
        final calls = <Json>[];
        final got = await modelGrade(
          fakeModels(scripted([row['reply']], calls)),
          step,
          '  The statement \n',
          ' my answer\n',
          key,
        );
        expect([got.grade, got.feedback, got.via], row['grade']);
        expect(calls, row['calls']);
      } else {
        final feedback = row['feedback']! as String;
        expect(quotesKey(feedback, key), row['quotes']);
        expect(
          safeFeedback(
            feedback,
            step: row['step']! as int,
            key: key,
            box: box,
            userTexts: strings(row['users']),
            codeSeen: row['code']! as bool,
          ),
          row['safe'],
        );
      }
    }
  });

  test('cards', () async {
    for (final row in golden('coach_relay_cards').cast<Json>()) {
      catchLog();
      final log = FakeLog('l');
      final session = Session(
        sid: 's',
        slug: 'two-sum',
        title: 't',
        url: 'u',
        cluster: null,
        log: 'l',
        started: 0,
        transport: 'phone',
        dev: 'd',
        gate: _gates((_) => log)('l', 'two-sum'),
      );
      final spec = row['case']! as Json;
      final out = await buildCards(_Cards(spec), session, const [
        'hash map',
      ], dryRun: spec['dry'] == true);
      expect(jsonEncode(out), jsonEncode(row['out']));
      expect([
        for (final e in log.rows) {...e}..remove('sid'),
      ], row['logged']);
    }
  });

  test('the fetched statement', () async {
    for (final row in golden('coach_relay_fetch').cast<Json>()) {
      catchLog();
      final got = await fetchStatement(
        't',
        fetch: (_) async => switch (row['question']) {
          'raise' => throw const SocketException('refused'),
          final question => question as Json?,
        },
      );
      expect(got == null ? null : [got.$1, got.$2], row['got']);
    }
  });
}

/// The `gateFor` of [restoreLive].
typedef PhaseGateFactory = PhaseGate Function(String log, String slug);
