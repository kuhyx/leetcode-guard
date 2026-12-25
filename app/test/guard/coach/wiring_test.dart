import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/req_check.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards_cli.dart';
import 'package:leetcode_guard/guard/coach/wiring.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/shipped.dart';
import 'package:test/test.dart';

import '../golden.dart';
import '../home.dart';

/// A home folder, a built copy in it and the toolbox both can hold.
({String home, Shipped shipped, Json box}) _install() {
  final home = tempHome().home;
  final shipped = Shipped('$home/copy');
  final box = golden('coach_toolbox_cards').cast<Json>().first['box']! as Json;
  put(shipped.toolbox, box);
  return (home: home, shipped: shipped, box: box);
}

/// Links the skill folder under [home] to a folder of its own.
String _link(String home) {
  final real = Directory('$home/repo/coach')..createSync(recursive: true);
  Directory('$home/.claude/skills').createSync(recursive: true);
  Link('$home/.claude/skills/leetcode').createSync(real.path);
  return real.resolveSymbolicLinksSync();
}

String _name(Json box) =>
    ((box['entries']! as List).first as Json)['name']! as String;

Models _models(List<Json> script) => Models(
  claude: (args, prompt, {required timeout}) async => {
    'result': jsonEncode(script.removeAt(0)),
  },
  limitHit: (reply) => false,
  free: (messages, {required timeout}) async =>
      throw const SocketException('no free model in a test'),
);

CardDelivery _delivery(String home) => CardDelivery(
  folder: cardsFolder(home),
  anki: AnkiConnect((body) => throw const SocketException('closed')),
  rules: cardRules,
);

void main() {
  group('the toolbox', () {
    test('is the one in the skill folder', () {
      final (:home, :shipped, :box) = _install();
      final skill = _link(home);
      put('$skill/toolbox.json', box);
      expect(skillFolder(home), skill);
      expect(toolboxFile(home, shipped), '$skill/toolbox.json');
    });

    test('is the shipped one while the skill link is missing', () {
      final (:home, :shipped, box: _) = _install();
      expect(skillFolder(home), '$home/.claude/skills/leetcode');
      expect(toolboxFile(home, shipped), shipped.toolbox);
    });

    test('is the shipped one while the skill folder has none', () {
      final (:home, :shipped, box: _) = _install();
      _link(home);
      expect(toolboxFile(home, shipped), shipped.toolbox);
      expect(toolboxFileFor(['cards', 'x'], home, shipped), shipped.toolbox);
    });

    test('has a new entry at the next read; add never writes share/', () {
      final (:home, :shipped, :box) = _install();
      final skill = _link(home);
      put('$skill/toolbox.json', box);
      final built = File(shipped.toolbox).readAsStringSync();
      final args = [
        'add',
        'Brand new trick',
        '--property',
        'brand-new',
        '--define',
        'brand-new=only the new trick has it',
      ];
      final errors = <String>[];
      expect(
        toolboxCardsMain(
          args,
          path: toolboxFileFor(args, home, shipped),
          load: loadToolboxJson,
          out: (_) {},
          err: errors.add,
        ),
        0,
        reason: '$errors',
      );
      final cards = CoachCards(
        () => toolboxFile(home, shipped),
        _delivery(home),
      );
      expect(cards.cardsFor(['Brand new trick']), hasLength(1));
      expect(File(shipped.toolbox).readAsStringSync(), built);
    });

    test('add aims at the skill folder even before it has a file', () {
      final (:home, :shipped, box: _) = _install();
      expect(
        toolboxFileFor(['--x', 'add', 'n'], home, shipped),
        '$home/.claude/skills/leetcode/toolbox.json',
      );
    });

    test('must be a JSON object', () {
      final path = '${tempHome().home}/list.json';
      put(path, <Object>[]);
      expect(() => loadToolboxJson(path), throwsFormatException);
    });
  });

  group('cards', () {
    test('are built, checked and delivered', () async {
      catchLog();
      final (:home, :shipped, :box) = _install();
      final cards = CoachCards(() => shipped.toolbox, _delivery(home));
      final found = cards.cardsFor([_name(box)]);
      expect(cards.validate('two-sum', found), isEmpty);
      expect(cards.validate('two-sum', [{}]), isNotEmpty);
      expect(await cards.deliver('two-sum', found), contains('not open'));
      expect(
        () => cards.cardsFor(['no such entry']),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            matches(RegExp('^[\'"]')),
          ),
        ),
      );
    });

    test('of the local coach are logged to its session', () async {
      catchLog();
      final (:home, :shipped, :box) = _install();
      final cards = CoachCards(() => shipped.toolbox, _delivery(home));
      final spec = jsonEncode({
        'slug': 'two-sum',
        'cards': cards.cardsFor([_name(box)]),
      });
      final session = '$home/session.jsonl';
      final build = cardBuilder(
        delivery: _delivery(home),
        logs: (environment) => SessionLogs(
          '$home/sessions',
          clock: DateTime.now,
          running: environment['LOG'],
        ),
        environment: {'LOG': session},
      );
      final done = await build(spec);
      expect(done.exitCode, 0, reason: done.output);
      expect(done.output, contains('1 cards'));
      expect(File(session).readAsStringSync(), contains('postmortem'));
      expect((await build('no json')).exitCode, 1);
    });
  });

  group('the gate', () {
    test('writes and reads the session log', () {
      final home = tempHome().home;
      final log = CoachLog(
        SessionLogs('$home/sessions', clock: DateTime.now),
        '$home/sessions/two-sum.jsonl',
      )..append('req');
      expect(log.hasCode(), isFalse);
      log.append('code', {'lines': 1});
      expect(log.hasCode(), isTrue);
      expect(log.events().map((e) => e['event']), ['req', 'code']);
    });

    test('asks shape and req_check', () async {
      final rules = CoachRules(
        _models([
          {'verdict': 'pass', 'missing': <String>[]},
          {'code': true},
        ]),
      );
      const box = Toolbox();
      expect(rules.isSql('SELECT a FROM b'), isFalse);
      final shaped = rules.shapeCheck('x');
      expect(shaped.via, isNotEmpty);
      final checked = await rules.reqCheck('statement', 'a block', box);
      expect(checked.verdict, isNotEmpty);
      await rules.looksLikeCode('hmm');
      expect(
        rules.reqNote(checked, 1, forced: false, limit: 3, box: box),
        isA<String>(),
      );
      expect(rules.refusal(1, 3, sql: false), isNotEmpty);
      expect(rules.splitRung('plain'), ('plain', null));
    });
  });

  group('the models', () {
    test('ask claude with the given environment', () async {
      final ran = <(String, List<String>, Map<String, String>?)>[];
      final models = realModels(
        environment: {'HOME': '/h', 'CLAUDE_BIN': '/h/claude'},
        run: (program, args, {environment, cwd, timeout}) async {
          ran.add((program, args, environment));
          return (code: 0, out: '{"result": "ok"}', err: '');
        },
      );
      final reply = await models.claude(
        ['-x'],
        'hello',
        timeout: const Duration(seconds: 5),
      );
      expect(reply['result'], 'ok');
      expect(ran.single.$2, contains('hello'));
      expect(ran.single.$3!['HOME'], '/h');
      expect(models.limitHit(reply), isLimitHit(reply));
    });

    test('fall back to the free chain', () async {
      final models = realModels(
        rungs: [
          (messages, {timeout = Duration.zero}) async =>
              const LocalReply(text: 'free', seconds: 0, promptTokens: 0),
        ],
      );
      final reply = await models.free([], timeout: const Duration(seconds: 5));
      expect(reply.text, 'free');
    });

    test('ask no real model once the time is up', () async {
      await expectLater(
        realModels().free([], timeout: Duration.zero),
        throwsA(isA<ModelDown>()),
      );
    });
  });

  test('a child has the cluster of its session and no other', () {
    final outer = {'A': '1', 'LEETCODE_COACH_CLUSTER': 'old'};
    expect(sessionEnvironment(outer, null), {'A': '1'});
    expect(sessionEnvironment(outer, 'new'), {
      'A': '1',
      'LEETCODE_COACH_CLUSTER': 'new',
    });
  });

  test('the local coach starts over the skill folder', () async {
    final folder = tempHome().home;
    put('$folder/SKILL.md', 'the rules');
    put('$folder/CLAUDE-post-mortem.md', 'the cards');
    final turns = localStart(folder)(
      statement: 'Two Sum',
      history: [],
      chat: (messages) async => const LocalReply(
        text: 'what forces it?',
        seconds: 0,
        promptTokens: 0,
      ),
      leakGuard: (reply, texts) => const [],
    );
    expect(await turns.respond('hi'), 'what forces it?');
  });

  test('the host answers from the files and modules', () async {
    catchLog();
    final (:home, :shipped, box: _) = _install();
    put(shipped.answerKey, {
      'problems': {
        'two-sum': {
          'design_rule': 'rule',
          'entries': ['x'],
          'also_accepted': <String>[],
          'key_requirements': <String>[],
          'postmortem_points': <String>[],
        },
      },
    });
    put(shipped.clusters, {
      'clusters': {
        'first': [
          {'slug': 'other'},
        ],
        'pairs': [
          {'slug': 'two-sum'},
        ],
      },
    });
    final models = _models([]);
    final logs = SessionLogs('$home/sessions', clock: DateTime.now);
    final tools = CoachCards(() => shipped.toolbox, _delivery(home));
    final host = CoachSeams(
      models: models,
      logs: logs,
      toolbox: () => toolboxFile(home, shipped),
      answerKey: shipped.answerKey,
      clusters: shipped.clusters,
      cardTools: tools,
      cardsDryRun: true,
      fetcher: (slug) async => (slug, 'text'),
    );
    expect(host.models, same(models));
    expect(host.cardTools, same(tools));
    expect(host.cardsDryRun, isTrue);
    expect(host.box().entries, isNotEmpty);
    expect(host.answers().keys, ['two-sum']);
    expect(await host.fetch('two-sum'), ('two-sum', 'text'));
    expect(
      await host.runCode('var f = () => 1;', '## Starter code'),
      isA<Json>(),
    );
    expect(host.gateRules, isA<CoachRules>());
    final day = DateTime(2026, 3, 4);
    final path = host.logPath('two-sum', day);
    expect(path, logs.path('two-sum', day: Day.local(day)));
    expect(host.logAt(path).path, path);
    expect(host.clusterOf('two-sum'), 'pairs');
    expect(host.clusterOf('none'), isNull);
  });
}
