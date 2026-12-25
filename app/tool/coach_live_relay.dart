/// Dev only: the real relay on loopback, every outside dependency faked.
///
/// `dart run tool/coach_live_relay.dart PORT DIR COACH_DATA [PACE_S]` serves
/// the real [Relay] (lane, backend, HTTP API, phone mirror) on
/// `127.0.0.1:PORT`, so that the app's own transport can be driven against
/// it (`tool/coach_live_check.sh`). Faked, so that nothing real is read or
/// written: claude (`LEETCODE_CLAUDE_BIN`, set by the caller), the statement,
/// the LeetCode Accepted probe, Anki (dry run), the free models and Firebase
/// (an in-process [FakeRtdb]). The toolbox and the answer key are the ones in
/// COACH_DATA. Session logs and the relay's own files go under DIR. Writes
/// `DIR/ready` once it listens and runs until SIGTERM or SIGINT.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/anki_connect.dart';
import 'package:leetcode_guard/guard/coach/local_backend.dart';
import 'package:leetcode_guard/guard/coach/make_cards.dart';
import 'package:leetcode_guard/guard/coach/relay_app.dart';
import 'package:leetcode_guard/guard/coach/relay_chat.dart';
import 'package:leetcode_guard/guard/coach/relay_coach.dart';
import 'package:leetcode_guard/guard/coach/relay_config.dart';
import 'package:leetcode_guard/guard/coach/relay_probe.dart';
import 'package:leetcode_guard/guard/coach/relay_rtdb.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/wiring.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';

import '../test/guard/coach/relay_rtdb_fakes.dart';

const _realPort = 8777;
const _usage = 'usage: coach_live_relay PORT DIR COACH_DATA [PACE_S]';

const _statement = '''
# 268. Missing Number (Easy)
Tags: Array, Hash Table, Math, Binary Search, Bit Manipulation, Sorting

Given an array `nums` containing `n` distinct numbers in the range `[0, n]`.

**Example 1:**

**Input:** nums = [3,0,1]

**Output:** 2

**Explanation:**

`n = 3` since there are 3 numbers, so all numbers are in the range `[0,3]`.

**Example 2:**

**Input:** nums = [0,1]

**Output:** 2

**Example 3:**

**Input:** nums = [9,6,4,2,3,5,7,0,1]

**Output:** 8

## Starter code (javascript)
```
var missingNumber = function(nums) {

};
```
''';

Future<LocalReply> _noFreeModel(
  List<ChatMessage> messages, {
  Duration timeout = Duration.zero,
}) async => throw const ModelDown('LiveCheck', 'the free models are cut off');

/// The relay's parts, all files under [root], the lists from [data].
CoachDeps _deps(String root, String data) {
  String toolbox() => '$data/toolbox.json';
  return CoachDeps(
    host: CoachSeams(
      models: realModels(rungs: const [_noFreeModel]),
      logs: SessionLogs('$root/sessions', clock: DateTime.now),
      toolbox: toolbox,
      answerKey: '$data/answer_key.json',
      clusters: '$data/clusters.json',
      cardTools: CoachCards(
        toolbox,
        CardDelivery(
          folder: '$root/cards',
          anki: AnkiConnect(
            (body) async => throw StateError('a dry run asks no Anki'),
          ),
          rules: cardRules,
        ),
      ),
      cardsDryRun: true,
      fetcher: (slug) async => ('Missing Number', _statement),
    ),
    flow: relayFlow,
    chat: CoachChat(startLocal: localStart(data), localChat: _noFreeModel),
    probe: AcceptedProbe(() async => const SolveProbe.known([], 'ok')),
    stateDir: '$root/relay',
    clockMs: nowMs,
  );
}

Future<void> main(List<String> args) async {
  final port = args.length < 3 ? null : int.tryParse(args[0]);
  final pace = args.length == 4 ? double.tryParse(args[3]) : 3.0;
  if (port == null || pace == null || args.length > 4) {
    stderr.writeln(_usage);
    exit(2);
  }
  if (port == _realPort) {
    stderr.writeln("refusing the real relay's port");
    exit(2);
  }
  final root = args[1];
  final relay = Relay(_deps(root, args[2]), port: port, paceSeconds: pace);
  final fake = FakeRtdb();
  await fake.open();
  final stopped = Completer<void>();
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) {
      if (!stopped.isCompleted) stopped.complete();
    });
  }
  await relay.start();
  relay.linkPhone(Rtdb(fake.url, () async => 'live-check'));
  File('$root/ready').writeAsStringSync('${relay.port}');
  await stopped.future;
  await relay.stop();
  await fake.server.close(force: true);
  exit(0);
}
