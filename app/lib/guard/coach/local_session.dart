/// A /leetcode coaching loop without Claude
/// (`leetcode_coach/local_session.py`).
///
/// Entered by `leetcode --local` (Ollama only), or by the REPL mid-session when
/// Claude reports a usage limit (`free`: OmniRoute first, Ollama only when the
/// gateway fails), with the turns so far, so that the model goes on where
/// Claude stopped. Every reply passes the no-solution gate. What it prints IS
/// the session.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/coach/claude_cli.dart';
import 'package:leetcode_guard/guard/coach/fetch_problem.dart';
import 'package:leetcode_guard/guard/coach/free_chain.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/local_coach.dart';
import 'package:leetcode_guard/guard/coach/omniroute_backend.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

/// Times the rejected cards go back to the model.
const cardRetries = 2;

/// The fetcher's exit code for a problem without a public statement.
const fetchPremium = 2;

/// Reads one block the user typed; null when the input ended.
typedef ReadBlock = String? Function();

/// Runs the problem fetcher on a slug or address.
typedef FetchRun = Future<Finished> Function(String problem);

/// Builds a deck of the model's cards. [environment] names the session log
/// for the card builder.
typedef DeliverCards = Future<(bool, String)> Function(
  Json payload,
  Map<String, String> environment,
);

/// Makes the local coach (`LocalCoach.start`).
typedef StartCoach = LocalCoach Function(
  String statement, {
  required List<ChatMessage> history,
  required CoachChat chat,
  LeakGuard? leakGuard,
});

/// The first message of the user, in place of `/leetcode <url> [stuck on]`.
String openingMessage(List<String> stuck) {
  final said = pythonStrip(stuck.join(' '));
  final told = said.isEmpty
      ? "I have not said what I'm stuck on."
      : "What I'm stuck on: $said";
  return 'Start the session. $told';
}

/// An explicit request to leave.
bool isQuit(String block) =>
    const {'quit', 'exit'}.contains(pythonStrip(block).toLowerCase());

/// The fetcher (`fetch_problem.py`) with its output taken as a text.
Future<Finished> runFetcher(
  String problem, {
  FetchProblem fetch = fetchProblem,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await fetchProblemMain(
    [problem],
    out: out,
    err: err,
    fetch: fetch,
  );
  return (code: code, out: '$out', err: '$err');
}

/// Statement and starter code, or null when it cannot be fetched.
Future<String?> fetchedStatement(
  String problem, {
  FetchRun run = runFetcher,
}) async {
  final done = await run(problem);
  return done.code == 0 ? done.out : null;
}

/// Statement and starter code, or what the user pastes when it cannot be
/// fetched.
Future<String?> fetchStatement(
  String problem,
  ReadBlock read, {
  required StringSink out,
  FetchRun run = runFetcher,
}) async {
  final done = await run(problem);
  if (done.code == 0) return done.out;
  final why = done.code == fetchPremium
      ? 'premium or unknown problem'
      : pythonStrip(done.err);
  out
    ..writeln('[could not fetch the problem: $why]')
    ..writeln('Paste the statement and starter code, then an empty line:');
  return read();
}

/// Asks before the model takes about 18 GB of the graphics card next to
/// another program that holds much of it. [ask] prints the question and gives
/// the answer; no answer is a no.
Future<bool> confirmGpu({
  required String? Function(String question) ask,
  required StringSink out,
  Future<bool> Function() loaded = modelLoaded,
  Future<List<({String name, int mib})>> Function() hogs = gpuHogs,
}) async {
  if (await loaded()) return true;
  final others = await hogs();
  if (others.isEmpty) return true;
  out.writeln(
    '[the GPU is busy -- loading the local model would compete with:]',
  );
  for (final (:name, :mib) in others) {
    out.writeln('    $name  $mib MiB');
  }
  final answer = ask('Load $ollamaModel anyway? [y/N] ') ?? '';
  return const {'y', 'yes'}.contains(pythonStrip(answer).toLowerCase());
}

/// The user declined to load the local model: the chain has no model left.
class GpuRefused implements Exception {
  /// The one there is.
  const new();

  @override
  String toString() => 'local model declined';
}

/// The free chain's last model: Ollama, once the user agrees to load it
/// (asked once).
class OllamaAfterGpuCheck {
  /// Nothing asked yet.
  new({required this.confirm, required this.out, this.ollama = askOllama});

  /// [confirmGpu] of this console.
  final Future<bool> Function() confirm;

  /// The console.
  final StringSink out;

  /// Ollama.
  final Rung ollama;

  /// Whether the user said yes.
  bool agreed = false;

  /// Says that the gateway is down, checks the graphics card once, asks
  /// Ollama.
  Future<LocalReply> call(
    List<ChatMessage> messages, {
    Duration timeout = ollamaTimeout,
  }) async {
    if (!agreed) {
      out.writeln('[OmniRoute down: local $ollamaModel via Ollama]');
      if (!await confirm()) {
        out.writeln('[not loading the local model]');
        throw const GpuRefused();
      }
      agreed = true;
    }
    return await ollama(messages, timeout: timeout);
  }
}

/// One session's model: OmniRoute, then [last].
CoachChat freeChat(Rung last, {Rung gateway = askGateway}) =>
    (messages) => askFree(messages, rungs: [gateway, last]);

/// The coaching without Claude, on one console.
class LocalSession {
  /// A session that reads with [read] and prints to [out].
  const new({
    required this.read,
    required this.out,
    required this.start,
    required this.deliver,
    required this.confirm,
    this.fetch = runFetcher,
    this.ollama = askOllama,
    this.gateway = askGateway,
  });

  /// The next block of the user.
  final ReadBlock read;

  /// The console.
  final StringSink out;

  /// Makes the coach.
  final StartCoach start;

  /// Makes the decks.
  final DeliverCards deliver;

  /// [confirmGpu] of this console.
  final Future<bool> Function() confirm;

  /// The problem fetcher.
  final FetchRun fetch;

  /// The local model.
  final Rung ollama;

  /// The free model behind OmniRoute.
  final Rung gateway;

  /// Prints one reply and builds its deck, feeding rejections back.
  Future<void> show(Turn turn, LocalCoach coach, [PhaseGate? gate]) async {
    var next = turn;
    for (var tries = 0; tries <= cardRetries; tries++) {
      final (display, payload) = splitCards(next.text);
      out.writeln(gate == null ? display : gate.afterReply(display));
      if (payload == null) return;
      final (ok, said) = await deliver(payload, gate?.environment ?? const {});
      out.writeln(said);
      if (ok) return;
      out.writeln('\n...');
      next = await coach.respond(
        'make_cards.py rejected the cards:\n$said\n'
        'Fix the named card and emit the whole ```cards block again.',
      );
    }
  }

  /// The block to send the coach; null when the phase gate refuses it.
  Future<String?> screen(PhaseGate? gate, String block) async {
    if (gate == null) return block;
    final (:sent, :note) = await gate.screen(block);
    if (note.isNotEmpty) out.writeln(note);
    return sent;
  }

  Future<LocalCoach?> _coach(
    String statement,
    List<ChatMessage> history,
    PhaseGate? gate, {
    required bool free,
  }) async {
    if (!free && !await confirm()) {
      out.writeln('[not loading the local model]');
      return null;
    }
    gate?.known = statement;
    final last = OllamaAfterGpuCheck(
      confirm: confirm,
      out: out,
      ollama: ollama,
    );
    final coach = start(
      statement,
      history: history,
      chat: free ? freeChat(last.call, gateway: gateway) : ollama,
      leakGuard: gate?.leaks,
    );
    final label = free
        ? 'free: $gatewayModel via OmniRoute'
        : 'local: $ollamaModel via Ollama';
    out.writeln('[$label]\n\n...');
    return coach;
  }

  /// Coaches without Claude until the user quits; the result is the exit code.
  /// [first] is sent before anything is read.
  ///
  /// [free] (the hand-over at a usage limit) coaches on OmniRoute first. With a
  /// [gate], every block passes the phase gate first and every reply the leak
  /// check; the caller screened [first].
  Future<int> run(
    String problem,
    List<ChatMessage> history,
    String first, {
    PhaseGate? gate,
    bool free = false,
  }) async {
    final statement = await fetchStatement(problem, read, out: out, run: fetch);
    if (statement == null || statement.isEmpty) return 1;
    try {
      final coach = await _coach(statement, history, gate, free: free);
      if (coach == null) return 1;
      await show(await coach.respond(first), coach, gate);
      for (
        var block = read();
        block != null && !isQuit(block);
        block = read()
      ) {
        final sent = await screen(gate, block);
        if (sent == null) continue;
        out.writeln('\n...');
        await show(await coach.respond(sent), coach, gate);
      }
    } on GpuRefused {
      out.writeln('[neither OmniRoute nor Ollama answered: try again later]');
      return 1;
    } on ModelDown catch (error) {
      guardLog('Ollama is not reachable: $error');
      out
        ..writeln('[Ollama is not reachable at $ollamaUrl: $error]')
        ..writeln('[start it with: systemctl start ollama]');
      return 1;
    } on ContextOverflow catch (error) {
      guardLog('local session ended: $error');
      out.writeln('[$error]');
      return 1;
    }
    return 0;
  }
}
