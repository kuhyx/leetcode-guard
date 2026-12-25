import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/program_calls.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/wiring.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/shipped.dart';
import 'package:test/test.dart';

import '../home.dart';

const Json _box = {
  'properties': {'cancels pairs': 'x with x is nothing', 'fast': 'O(1)'},
  'entries': [
    {
      'name': 'XOR',
      'aliases': ['^'],
      'properties': ['cancels pairs'],
    },
  ],
};
const Json _own = {
  'properties': {'fast': 'old words', 'keeps order': 'first in, first out'},
  'entries': [
    {'name': 'XOR', 'aliases': <String>[], 'properties': <String>[]},
    {
      'name': 'queue',
      'aliases': <String>[],
      'properties': ['keeps order'],
    },
  ],
};
const Json _question = {
  'questionFrontendId': '1',
  'title': 'Two Sum',
  'difficulty': 'Easy',
  'content': '<p>Add <b>two</b>.</p>',
  'isPaidOnly': false,
  'codeSnippets': [
    {'langSlug': 'python3', 'code': 'class S: ...'},
  ],
  'topicTags': [
    {'name': 'Array'},
  ],
  'hints': ['a map'],
};

/// The program over a home folder of its own.
class _Program {
  new() : home = tempHome().home {
    final shipped = Shipped('$home/copy');
    put(shipped.toolbox, _box);
    put(shipped.clusters, {
      'clusters': {
        'pairs': [
          {'slug': 'two-sum'},
        ],
      },
    });
    File('${shipped.coachFolder}/SKILL.md').writeAsStringSync('Be brief.');
    File('${shipped.coachFolder}/CLAUDE-post-mortem.md')
        .writeAsStringSync('Post-mortem rules.');
  }

  final String home;
  Object? question = _question;
  bool dryRun = false;
  int freeAsked = 0;

  String get own => '$home/own.json';

  /// All lines of the call [name] when stdin holds [lines].
  Future<List<Json>> lines(String name, List<Object?> lines) async {
    final out = StringBuffer();
    final shipped = Shipped('$home/copy');
    final left = [...lines];
    final code = await programCall(
      [name],
      ProgramCalls(
        shipped: shipped,
        toolbox: () => shipped.toolbox,
        logs: SessionLogs('$home/logs', clock: () => DateTime(2026, 12, 25)),
        delivery: CardDelivery(
          folder: '$home/cards',
          anki: AnkiConnect((_) async => throw const SocketException('down')),
          rules: cardRules,
          run: (_, _, _) async => throw const FormatException('no deck today'),
        ),
        models: Models(
          claude: (_, _, {required timeout}) async => throw StateError('no'),
          limitHit: isLimitHit,
          free: (_, {required timeout}) async {
            freeAsked++;
            throw const SocketException('down');
          },
        ),
        fetch: (_) async => switch (question) {
          final Exception error => throw error,
          final found => found as Json?,
        },
        dryRun: dryRun,
      ),
      read: () async => left.isEmpty ? null : jsonEncode(left.removeAt(0)),
      out: out,
      err: StringBuffer(),
    );
    expect(code, 0);
    return [
      for (final line in const LineSplitter().convert('$out'))
        jsonDecode(line) as Json,
    ];
  }

  Future<Object?> result(String name, [Json args = const {}]) async {
    final line = (await lines(name, [args])).single;
    expect(line.keys, ['result'], reason: '$line');
    return line['result'];
  }

  Future<Json> error(String name, [Json args = const {}]) async =>
      (await lines(name, [args])).single['error']! as Json;
}

void main() {
  late _Program program;
  setUp(() => program = _Program());

  test('fetch gives the statement without starter code and hints', () async {
    expect(await program.result('fetch', {'problem': 'two-sum'}), {
      'slug': 'two-sum',
      'title': 'Two Sum',
      'difficulty': 'easy',
      'statement_md': allOf(contains('two'), isNot(contains('a map'))),
      'starter': {'python3': 'class S: ...'},
      'kind': 'algo',
    });
    program.question = {
      ..._question,
      'topicTags': [
        {'name': 'Database'},
      ],
    };
    final sql = await program.result('fetch', {'problem': 'x'});
    expect((sql! as Json)['kind'], 'sql');
  });

  test('fetch says why there is no problem', () async {
    Future<Object?> kind(Object? question, [String slug = 'x']) async {
      program.question = question;
      return (await program.error('fetch', {'problem': slug}))['kind'];
    }

    expect(await kind(null), 'lookup');
    expect(await kind({..._question, 'isPaidOnly': true}), 'lookup');
    expect(await kind(const FetchFailure('HTTP Error 500')), 'os');
    expect(await kind(_question, 'Not A Slug'), 'value');
    expect(await program.error('fetch'), {
      'kind': 'value',
      'message': 'problem must be a string',
    });
  });

  test('prompt holds the rules, the post-mortem and the problem', () async {
    expect(
      await program.result('prompt', {'statement': 'Add two.'}),
      allOf(
        startsWith('Be brief.'),
        contains('Post-mortem rules.'),
        endsWith('Add two.\n'),
      ),
    );
    expect(await program.result('skill'), 'Be brief.');
  });

  test("the toolbox is the coach's plus the caller's own entries", () async {
    final args = {'own': program.own};
    Future<List<Object?>> names() async {
      final box = (await program.result('toolbox', args))! as Json;
      return [
        for (final entry in box['entries']! as List) (entry as Json)['name'],
      ];
    }

    expect(await names(), ['XOR']);
    put(program.own, _own);
    expect(await names(), ['XOR', 'queue']);
    final box = (await program.result('toolbox', args))! as Json;
    expect((box['properties']! as Json)['fast'], 'O(1)');
    expect((box['entries']! as List).first, (_box['entries']! as List).first);
    final said = {...args, 'said': <String>[]};
    expect(
      await program.result('leaked', {...said, 'reply': 'Use a queue or ^ ?'}),
      ['XOR', 'queue'],
    );
    File(program.own).writeAsStringSync('torn');
    expect(await names(), ['XOR']);
  });

  test("add writes the caller's file only", () async {
    final coachs = File('${program.home}/copy/share/toolbox.json');
    final before = coachs.readAsStringSync();
    final entry = {
      'name': 'table',
      'aliases': ['map'],
      'properties': ['fast'],
    };
    expect(await program.result('add', {...entry, 'own': program.own}), entry);
    expect(coachs.readAsStringSync(), before);
    expect(File(program.own).readAsStringSync(), contains('"table"'));
    final again = await program.error('add', {...entry, 'own': program.own});
    expect(again['kind'], 'value');
  });

  test("check asks the caller's model, then the free one", () async {
    final args = {'statement': 'S', 'text': 'fast', 'own': program.own};
    final asked = await program.lines('check', [
      args,
      {
        'answer': {
          'verdict': 'incomplete',
          'missing': ['cancels pairs', 'invented'],
        },
      },
    ]);
    expect((asked.first['ask']! as Json).keys, ['system', 'prompt', 'schema']);
    expect(asked.last['result'], {
      'verdict': 'incomplete',
      'missing': ['cancels pairs'],
    });
    expect(program.freeAsked, 0);
    final refused = await program.lines('check', [
      args,
      {'error': 'limit'},
    ]);
    expect(refused.last['result'], {
      'verdict': 'unverified',
      'missing': <String>[],
    });
    expect(program.freeAsked, 1);
  });

  test('cards are checked, then delivered', () async {
    final cards = {
      'cards': [
        {'front': 'Toolbox: cancels pairs?', 'back': 'XOR'},
      ],
    };
    program.dryRun = true;
    expect(await program.result('cards', cards), '1 cards checked (dry run)');
    program.dryRun = false;
    expect((await program.error('cards', cards))['message'], 'no deck today');
    final none = await program.error('cards', {'cards': <Json>[]});
    expect(none['kind'], 'value');
  });

  test('log writes a session event', () async {
    final args = {
      'slug': 'two-sum',
      'event': 'req',
      'fields': {'text': 'fast'},
    };
    expect(await program.result('log', args), null);
    expect(
      File('${program.home}/logs/2026-12-25-two-sum.jsonl').readAsStringSync(),
      contains('"text": "fast"'),
    );
    expect(
      (await program.error('log', {...args, 'event': 'x'}))['kind'],
      'value',
    );
    expect(
      (await program.error('log', {...args, 'fields': 1}))['kind'],
      'other',
    );
  });

  test('clusters and due re-tests', () async {
    expect(await program.result('clusters'), [
      {
        'name': 'pairs',
        'problems': ['two-sum'],
      },
    ]);
    expect(await program.result('due'), isEmpty);
    put('${program.home}/logs/2026-12-01-two-sum.jsonl', {'event': 'review'});
    final due = (await program.result('due'))! as List;
    expect((due.single as Json)['due'], '2026-12-04');
  });

  test('a caller that says nothing, and a name that is no call', () async {
    final silent = (await program.lines('skill', [])).single['error']! as Json;
    expect(silent['message'], 'the caller sent no JSON object');
    final err = StringBuffer();
    final shipped = Shipped(program.home);
    final code = await programCall(
      ['nothing'],
      ProgramCalls(
        shipped: shipped,
        toolbox: () => shipped.toolbox,
        logs: SessionLogs(program.home, clock: DateTime.now),
        delivery: CardDelivery(
          folder: program.home,
          anki: AnkiConnect((_) async => ''),
          rules: cardRules,
        ),
        models: realModels(),
      ),
      read: () async => null,
      out: StringBuffer(),
      err: err,
    );
    expect(code, 2);
    expect('$err', contains('call <name>'));
  });
}
