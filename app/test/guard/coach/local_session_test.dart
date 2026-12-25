import 'dart:io';

import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/eval_local.dart';
import 'package:leetcode_guard/guard/coach/gate_detector.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/coach/local_session.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/repl.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import '../golden.dart';

class _Log implements GateLog {
  final written = <Json>[];
  @override
  String get path => '/s.jsonl';
  @override
  void append(String event, [Json fields = const {}]) =>
      written.add({'event': event, ...fields});
  @override
  List<Json> events() => written;
  @override
  bool hasCode() => written.any((e) => e['event'] == 'code');
}

class _Rules implements GateRules {
  @override
  bool isSql(String statement) => false;
  @override
  ReqCheck shapeCheck(String block) => throw StateError('no SQL here');
  @override
  Future<ReqCheck> reqCheck(String statement, String block, Toolbox box) =>
      throw StateError('no list here');
  @override
  Future<bool> looksLikeCode(String block) async => false;
  @override
  String reqNote(
    ReqCheck result,
    int tries, {
    required bool forced,
    required int limit,
    required Toolbox box,
  }) => '';
  @override
  String refusal(int tries, int limit, {required bool sql}) => 'refused';
  @override
  (String, String?) splitRung(String text) => (text, null);
}

const GateDetector _detector = (
  starterIdentifiers: starterIdentifiers,
  allowedText: allowedText,
  offendingSnippets: offendingSnippets,
);

LocalReply _reply(String text) =>
    LocalReply(text: text, seconds: 1, promptTokens: 1);

void main() {
  late Directory root;
  late StringBuffer out;
  late List<String?> typed;
  late List<String> models;
  late List<Object> local;
  late List<Object> free;
  late List<(Json, Map<String, String>)> decks;
  late List<bool> accepted;
  late bool yes;
  late Finished fetched;

  setUp(() {
    root = Directory.systemTemp.createTempSync('session');
    for (final name in ['SKILL.md', 'CLAUDE-post-mortem.md']) {
      File('${root.path}/$name').writeAsStringSync('rules\n');
    }
    out = StringBuffer();
    typed = [];
    models = [];
    local = [];
    free = [];
    decks = [];
    accepted = [];
    yes = true;
    fetched = (code: 0, out: 'the problem', err: '');
  });
  tearDown(() => root.deleteSync(recursive: true));

  // Answers from the queue: a text is a reply, anything else is thrown.
  Future<LocalReply> next(List<Object> queue) async {
    final one = queue.isEmpty ? 'Is it sorted?' : queue.removeAt(0);
    if (one is Exception) throw one;
    return _reply(one as String);
  }

  LocalCoach start(
    String statement, {
    required List<ChatMessage> history,
    required CoachChat chat,
    LeakGuard? leakGuard,
  }) => LocalCoach.start(
    statement,
    skillFolder: root.path,
    gate: _detector,
    history: history,
    chat: chat,
    leakGuard: leakGuard,
  );

  LocalSession session() => LocalSession(
    read: () => typed.isEmpty ? null : typed.removeAt(0),
    out: out,
    start: start,
    deliver: (payload, environment) async {
      decks.add((payload, environment));
      return (accepted.removeAt(0), 'built');
    },
    confirm: () async => yes,
    fetch: (_) async => fetched,
    ollama: (messages, {timeout = Duration.zero}) {
      models.add('ollama');
      return next(local);
    },
    gateway: (messages, {timeout = Duration.zero}) {
      models.add('gateway');
      return next(free);
    },
  );

  PhaseGate gate(_Log log) => PhaseGate(
    log: log,
    toolbox: const Toolbox(),
    rules: _Rules(),
    source: () async => 'the problem',
  );

  test('fixed texts are those of Python', () async {
    final rows = golden('coach_session').single as Map<String, Object?>;
    for (final row in (rows['openers']! as List).cast<List<Object?>>()) {
      expect(openingMessage((row[0]! as List).cast()), row[1]);
    }
    for (final row in (rows['quits']! as List).cast<List<Object?>>()) {
      expect(isQuit(row[0]! as String), row[1], reason: '${row[0]}');
    }
    expect(evalTurns, rows['turns']);
    final repl = Repl(
      local: session(),
      openGate: (_) => throw StateError('none'),
      report: (rest) async => 7 + rest.length,
      cluster: (argv, start) => start(['x']),
      ask: (arguments, prompt, env) => throw StateError('no Claude'),
    );
    expect(await repl.run(['--help']), 0);
    expect('$out', rows['usage']);
    expect(await repl.run(['report', 'a']), 8);
    expect(await repl.run([]), 0);
  });

  test('a block ends at an empty line', () {
    String? read(List<String?> lines) =>
        readBlock(() => lines.removeAt(0), out);
    expect(read(['', ' ', 'a', ' b', '']), 'a\n b');
    expect(read(['a', null]), 'a');
    expect(read([null]), isNull);
    expect('$out', startsWith('\nyou> '));
  });

  test('the fetcher and its failures', () async {
    final done = await runFetcher('two-sum', fetch: (_) async => null);
    expect(done.code, fetchPremium);
    expect(done.err, contains('premium-only'));
    expect(await fetchedStatement('x', run: (_) async => fetched), isNotNull);
    fetched = done;
    expect(await fetchedStatement('x', run: (_) async => fetched), isNull);
    Future<String?> ask(int code) => fetchStatement(
      'x',
      () => 'pasted',
      out: out,
      run: (_) async => (code: code, out: '', err: ' no net\n'),
    );
    expect(await ask(2), 'pasted');
    expect(await ask(1), 'pasted');
    expect('$out', contains('[could not fetch the problem: no net]\n'));
    expect('$out', contains('premium or unknown problem]'));
  });

  test('asks before it takes a busy graphics card', () async {
    Future<bool> ask(bool loaded, int hogs, String? answer) => confirmGpu(
      ask: (_) => answer,
      out: out,
      loaded: () async => loaded,
      hogs: () async => [
        for (var i = 0; i < hogs; i++) (name: 'game', mib: 900),
      ],
    );
    expect(await ask(true, 1, null), isTrue);
    expect(await ask(false, 0, null), isTrue);
    expect(await ask(false, 1, ' YES '), isTrue);
    expect(await ask(false, 1, null), isFalse);
    expect('$out', contains('    game  900 MiB\n'));
  });

  test('coaches locally, screens blocks and feeds cards back', () async {
    final log = _Log();
    const cards = 'Done?\n```cards\n{"slug": "s"}\n```';
    local.addAll([cards, cards]);
    accepted.addAll([false, true]);
    typed.addAll(['x = 1;', 'words', 'quit']);
    final code = await session().run('p', [], 'go', gate: gate(log));
    expect(code, 0);
    expect(decks.first.$2, {'LEETCODE_COACH_LOG': '/s.jsonl'});
    expect('$out', contains('[local: '));
    expect('$out', contains('refused\n'));
    expect(models, ['ollama', 'ollama', 'ollama']);
  });

  test('without a gate the cards go on and input may end', () async {
    local.add('Ok?\n```cards\n{}\n```');
    accepted.add(true);
    typed.add('words');
    expect(await session().run('p', [], 'go'), 0);
    expect(decks.single.$2, isEmpty);
  });

  test('ends with 1 when there is nothing to coach with', () async {
    yes = false;
    expect(await session().run('p', [], 'go'), 1);
    free.add(const ModelDown('URLError', 'down'));
    expect(await session().run('p', [], 'go', free: true), 1);
    expect('$out', contains('[neither OmniRoute nor Ollama answered'));
    yes = true;
    local.add(const ModelDown('URLError', 'refused'));
    expect(await session().run('p', [], 'go'), 1);
    expect('$out', contains('[Ollama is not reachable at '));
    local.add(const ContextOverflow('too long'));
    expect(await session().run('p', [], 'go'), 1);
    expect('$out', contains('[too long]\n'));
    fetched = (code: 0, out: '', err: '');
    expect(await session().run('p', [], 'go'), 1);
    expect('${const GpuRefused()}', 'local model declined');
  });

  test('asks about the card once on the free chain', () async {
    free.addAll([
      const ModelDown('URLError', 'down'),
      const ModelDown('URLError', 'down'),
    ]);
    typed.add('words');
    expect(await session().run('p', [], 'go', free: true), 0);
    expect('[OmniRoute down'.allMatches('$out'), hasLength(1));
    expect(models, ['gateway', 'ollama', 'gateway', 'ollama']);
  });

  Repl repl(
    List<Json> replies,
    List<(List<String>, String)> asked, {
    Map<String, String> environment = const {},
  }) => Repl(
    local: session(),
    openGate: (_) => gate(_Log()),
    report: (_) async => 0,
    cluster: (argv, start) => start(['chosen']),
    environment: environment,
    ask: (arguments, prompt, env) async {
      expect(env, {'LEETCODE_COACH_LOG': '/s.jsonl'});
      asked.add((arguments, prompt));
      return replies.removeAt(0);
    },
  );

  test('resumes the Claude session and hands over at its limit', () async {
    final asked = <(List<String>, String)>[];
    typed.addAll(['x = 1;', 'words', 'more', 'quit']);
    final replies = <Json>[
      {'session_id': 'abc', 'result': 'first?'},
      {'result': 'second?'},
      {'result': "You've hit your limit"},
    ];
    expect(await repl(replies, asked).run(['two-sum', 'loops']), 0);
    expect(asked.first.$1, ['--model', 'opus']);
    expect(asked.first.$2, '/leetcode two-sum loops');
    expect(asked[1].$1, ['--model', 'opus', '--resume', 'abc']);
    expect(asked[1].$2, 'words');
    expect('$out', contains('-- continuing on the free models]'));
    expect('$out', contains('[free: '));
  });

  test('quits, gives up without a session, starts on the free ones', () async {
    final asked = <(List<String>, String)>[];
    final replies = <Json>[
      {'session_id': 'abc'},
      {'result': 'who?'},
      {'result': "You've hit your limit"},
    ];
    final model = {modelVariable: 'sonnet'};
    expect(await repl(replies, asked, environment: model).run(['due']), 0);
    expect(asked.single.$1, ['--model', 'sonnet']);
    expect(await repl(replies, asked).run(['p']), 1);
    expect(await repl(replies, asked).run(['p']), 0);
    expect('$out', contains('-- switching to the free models]'));
    expect(await repl(replies, asked).run(['--local', 'p']), 0);
  });

  test('the eval run prints a table and keeps the transcript', () async {
    var passes = 0;
    Future<int> run(List<Object> queue) => evalLocal(
      start: start,
      detector: _detector,
      folder: '${root.path}/eval',
      out: out,
      now: () => DateTime(2026, 1, 2, 3, 4, 5 + passes++),
      fetch: (_) async => fetched,
      ollama: (messages, {timeout = Duration.zero}) => next(queue),
    );
    expect(await run([]), 0);
    expect(
      '$out',
      contains('   1   1.0     1    False    True     True  True'),
    );
    expect('$out', contains('PASS  transcript: '));
    expect(await run(['ok', for (var i = 0; i < 18; i++) 'No task.']), 1);
    expect(
      File('${root.path}/eval/eval-20260102-030405.md').readAsStringSync(),
      startsWith('## Turn 1\n\n**kuhy:** Start the session.'),
    );
    fetched = (code: 1, out: '', err: 'x');
    expect(run([]), throwsA(isA<ProcessException>()));
  });
}
