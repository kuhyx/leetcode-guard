/// `tool/lc_module.dart`: a tutor module for one task, and the lock that comes
/// back after it. With a fake tutor and a fake `systemctl`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../tool/lc_module.dart';
import '../support/script_box.dart';

Map<String, dynamic> _plan(List<(String, String, int)> rows) => {
  'modules': [
    for (final (id, status, cards) in rows)
      {'id': id, 'status': status, 'cards': cards},
  ],
};

NewModule _module({
  String title = 't',
  String summary = 's',
  List<String> urls = const ['https://a'],
}) => (id: 'a', title: title, summary: summary, urls: urls);

void main() {
  late String home;
  late File curriculum;
  late String subject;

  setUp(() {
    home = tempHome();
    curriculum = File('$home/repo/leetcode_guard/curriculum.json');
    subject = '$home/.local/share/tutor/subjects/s';
    put(
      curriculum.path,
      jsonEncode({
        'version': 1,
        'units': [
          {
            'id': 'u',
            'tutor': {
              'subject': 's',
              'modules': ['u'],
            },
          },
          {'id': 'v', 'tags': <String>[]},
        ],
      }),
    );
  });

  group('verdict', () {
    const ids = ['a', 'b'];
    for (final (what, rows, idle, expected) in [
      (
        'one still drafts',
        [('a', 'ready', 12), ('b', 'generating', 0)],
        Duration.zero,
        Verdict.wait,
      ),
      (
        'all have cards',
        [('a', 'ready', 12), ('b', 'mastered', 9)],
        Duration.zero,
        Verdict.ready,
      ),
      (
        'ready with no card is not ready',
        [('a', 'ready', 0), ('b', 'ready', 9)],
        Duration.zero,
        Verdict.wait,
      ),
      (
        'one failed',
        [('a', 'failed', 0), ('b', 'ready', 9)],
        Duration.zero,
        Verdict.stuck,
      ),
      (
        'not begun yet',
        [('a', 'locked', 0), ('b', 'ready', 9)],
        const Duration(minutes: 1),
        Verdict.wait,
      ),
      (
        'never begun',
        [('a', 'locked', 0), ('b', 'ready', 9)],
        idleLimit,
        Verdict.stuck,
      ),
      ('one is gone', [('a', 'ready', 3)], Duration.zero, Verdict.stuck),
      (
        'a draft may take longer than the idle limit',
        [('a', 'generating', 0), ('b', 'locked', 0)],
        idleLimit * 10,
        Verdict.wait,
      ),
    ]) {
      test(what, () => expect(verdict(_plan(rows), ids, idle), expected));
    }
  });

  test('a unit gets each module once', () {
    mapUnit(curriculum, 'u', ['x', 'u']);
    mapUnit(curriculum, 'u', ['x']);
    expect(subjectOf(curriculum, 'u'), 's');
    final doc = jsonDecode(curriculum.readAsStringSync());
    expect(
      doc,
      containsPair(
        'units',
        contains(
          containsPair('tutor', {
            'subject': 's',
            'modules': ['u', 'x'],
          }),
        ),
      ),
    );
    expect(() => mapUnit(curriculum, 'v', ['x']), throwsA(isA<Refused>()));
  });

  test('the real curriculum keeps its content', () {
    final real = File('$repo/leetcode_guard/curriculum.json');
    final copy = real.copySync('$home/real.json');
    final unit = RegExp(r'"id": "([^"]+)"[^}]*?"tutor": \{')
        .firstMatch(real.readAsStringSync())!
        .group(1)!;
    mapUnit(copy, unit, []);
    expect(
      jsonDecode(copy.readAsStringSync()),
      jsonDecode(real.readAsStringSync()),
    );
  });

  test('a pin keeps the older ones', () {
    final file = File('$home/pinned.json')
      ..writeAsStringSync('{"old": ["https://o"]}');
    pin(file, [_module()]);
    expect(jsonDecode(file.readAsStringSync()), {
      'old': ['https://o'],
      'a': ['https://a'],
    });
  });

  for (final (what, module) in [
    ('a long title', _module(title: 't' * 81)),
    ('a long summary', _module(summary: 's' * 301)),
    ('a page with no https', _module(urls: ['http://a'])),
    ('no page', _module(urls: [])),
  ]) {
    test('$what is refused', () {
      expect(() => checkModules([module]), throwsA(isA<Refused>()));
    });
  }

  for (final args in [
    <String>[],
    ['--unit', 'u', '--after', 'u'],
    ['--unit', 'u', '--after', 'u', '--module', 'a', 't', 's'],
    ['--unit', '--after', 'u', '--module', 'a', 't', 's', 'https://a'],
  ]) {
    test('bad arguments are refused: $args', () {
      expect(() => parseAdd(args), throwsA(isA<Refused>()));
    });
  }

  group('with a fake tutor', () {
    final said = <String>[];
    late LcModule action;
    String calls() => read('$home/calls.log');

    setUp(() {
      said.clear();
      put('$subject/plan.json', jsonEncode(_plan([('a', 'ready', 2)])));
      put('$home/calls.log', '');
      putProgram(
        '$home/src/tutor/.venv/bin/python',
        '#!/bin/bash\n[[ -e "$home/broken" ]] && { echo clash >&2; exit 1; }\n'
            'echo "tutor \$3" >>"$home/calls.log"; echo inserted\n',
      );
      putProgram(
        '$home/systemctl',
        '#!/bin/bash\necho "systemctl \$*" >>"$home/calls.log"\necho active\n',
      );
      action = LcModule(
        home: home,
        repo: '$home/repo',
        systemctl: '$home/systemctl',
        poll: const Duration(milliseconds: 20),
        say: said.add,
      );
    });

    final request = parseAdd([
      ...['--unit', 'u', '--after', 'u'],
      ...['--module', 'a', 't', 's', 'https://a', 'https://b'],
    ]);

    test('add backs up, inserts, pins, maps, stops, then re-arms', () async {
      await action.add(request, (args, log) async {
        expect(calls(), contains('--user stop leetcode-guard.timer'));
        expect(args, ['rearm', 's', 'a']);
        expect(log, startsWith('$home/.local/state/leetcode-guard/lc-module-'));
      });
      expect(
        calls().split('\n').first,
        'tutor ["s","u",[{"id":"a","title":"t","summary":"s"}]]',
      );
      expect(read('$subject/pinned.json'), contains('https://b'));
      expect(curriculum.readAsStringSync(), contains('"a"'));
      final [backup] = names('$home/.local/share/tutor/backups');
      expect(names('$home/.local/share/tutor/backups/$backup'), ['plan.json']);
    });

    test('a tutor that refuses changes no lock and no mapping', () async {
      put('$home/broken', '');
      final before = curriculum.readAsStringSync();
      await expectLater(
        action.add(request, (_, _) async => fail('re-armed')),
        throwsA(isA<Refused>()),
      );
      expect(curriculum.readAsStringSync(), before);
      expect(calls(), isEmpty);
    });

    test('the lock is back when the cards are there', () async {
      expect(await action.rearm('s', ['a']), isTrue);
      expect(
        calls(),
        contains('start leetcode-guard.timer leetcode-guard.service'),
      );
    });

    test('a failed module brings the lock back too', () async {
      put('$subject/plan.json', jsonEncode(_plan([('a', 'failed', 0)])));
      expect(await action.rearm('s', ['a']), isFalse);
      expect(calls(), contains('--user start'));
    });

    test('a plan that cannot be read for a moment does not end it', () async {
      put('$subject/plan.json', '{"mod');
      final back = action.rearm('s', ['a']);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls(), isEmpty);
      put('$subject/plan.json', jsonEncode(_plan([('a', 'ready', 2)])));
      expect(await back, isTrue);
      expect(said.first, contains('cannot read the plan'));
    });
  });
}
