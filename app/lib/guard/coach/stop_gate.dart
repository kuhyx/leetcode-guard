/// The Stop hook of a /leetcode session: refuses a reply that hands kuhy a
/// line of code (`leetcode_coach/stop_gate.py`).
///
/// Before kuhy's first code it also bounces a reply that names a toolbox entry
/// he has not named himself. A refused reply is judged again after its
/// rewrite, at most [maxBlocks] times a prompt, then the gate lets it through.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach/gate_detector.dart';
import 'package:leetcode_guard/guard/coach/local_prompt.dart';
import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Rewrites per prompt before the gate lets the reply through.
const maxBlocks = 2;

const _command =
    '"content":"<command-message>leetcode</command-message>'
    r'\n<command-name>/leetcode</command-name>"';
final _spaces = RegExp('$pySpace+', unicode: true);

/// One Stop event's judge.
class StopGate {
  /// A gate that knows its skill by [skillFolders] and counts in
  /// [stateFolder].
  const new({
    required this.skillFolders,
    required this.stateFolder,
    required this.toolboxPath,
    this.log,
  });

  /// The gate of the hook's [environment]. [packageFolder] is where the skill
  /// really lies; the link to it in `.claude/skills` arms the gate too.
  factory of(
    Map<String, String> environment, {
    required String packageFolder,
    required String toolboxPath,
  }) {
    final home = environment['HOME'] ?? '';
    return StopGate(
      skillFolders: ['$home/.claude/skills/leetcode', packageFolder],
      stateFolder: '$home/.claude/state/leetcode',
      toolboxPath: toolboxPath,
      log: environment[sessionLogVariable],
    );
  }

  /// The base folders a model-invoked skill load may print.
  final List<String> skillFolders;

  /// Where the blocks of each session are counted.
  final String stateFolder;

  /// The toolbox whose names must not come before kuhy's code.
  final String toolboxPath;

  /// The session log of the REPL; null or empty in the TUI.
  final String? log;

  /// Judges the Stop event in [input] (stdin) and writes a block decision to
  /// [out], or nothing. The result is the exit code.
  int run(List<int> input, {required StringSink out}) {
    try {
      return _run(input, out);
    } on Exception catch (error) {
      guardLog('leetcode stop gate failed: $error');
      return 1;
    }
  }

  int _run(List<int> input, StringSink out) {
    // Dart would drop a byte order mark that Python refuses.
    if (input case [0xef, 0xbb, 0xbf, ...]) {
      throw const FormatException('byte order mark before the event');
    }
    final data = decodeLine(utf8.decode(input));
    if (data is! Json) throw const FormatException('the event is no object');
    final path = data.containsKey('transcript_path')
        ? data['transcript_path']
        : '';
    if (path is! String) {
      throw const FormatException('transcript_path is no string');
    }
    if (path.contains('\x00') || !FileSystemEntity.isFileSync(path)) return 0;
    // The transcript still lacks the reply under judgement; the event has it.
    final last = data['last_assistant_message'];
    final reply = _truthy(last) ? pythonStr(last) : '';
    final raw = utf8.decode(File(path).readAsBytesSync(), allowMalformed: true);
    final reason = verdict(raw, reply);
    if (reason == null) return 0;
    final before = _blocksSoFar(
      pythonStr(data['session_id']),
      pythonStr(data['prompt_id']),
    );
    if (before >= maxBlocks) return 0;
    out.writeln(plainJson({'decision': 'block', 'reason': reason}));
    return 0;
  }

  /// Why [reply] to the transcript [raw] is refused, or null when it may
  /// stand.
  String? verdict(String raw, String reply) {
    final markers = [
      _command,
      for (final folder in skillFolders)
        '"text":"Base directory for this skill: $folder',
    ];
    if (reply.isEmpty || !markers.any(raw.contains)) return null;
    final entries = transcriptLines(raw);
    final users = [
      for (final entry in entries)
        if (entry['type'] == 'user') kuhyText(entry),
    ];
    if (users.any((u) => pyStrip(u) == 'reveal')) return null;
    if (!_codeSeen(users)) {
      final named = leakedNames(reply, users, loadToolboxSafe(toolboxPath));
      if (named.isNotEmpty) return gateReasonLeak(named.join(', '));
    }
    final identifiers = starterIdentifiers(entries);
    if (identifiers.isEmpty) return null;
    final bad = offendingSnippets(reply, identifiers, allowedText(entries));
    if (bad.isEmpty) return null;
    return 'leetcode gate: your reply hands kuhy code they can paste \u2014 '
        '${bad.map((b) => '`$b`').join('; ')}. Rewrite it without that '
        'snippet: describe the data or name the construct, and keep the one '
        'question at the end.';
  }

  /// The REPL's log says whether code came. Without one, a code block among
  /// kuhy's own turns does (regex only: a hook must not wait on a model).
  bool _codeSeen(List<String> users) => switch (log) {
    final path? when path.isNotEmpty => hasCode(path),
    _ => users.any((u) => regexVerdict(pyStrip(u)) ?? false),
  };

  /// How often this prompt's reply was sent back before; counts this time.
  int _blocksSoFar(String session, String prompt) {
    final name = '$session.blocks';
    final state = File(name.startsWith('/') ? name : '$stateFolder/$name');
    final earlier = state.existsSync()
        ? state.readAsStringSync().split(_spaces)
        : const <String>[];
    final before = earlier.where((w) => w.isNotEmpty && w == prompt).length;
    Directory(stateFolder).createSync(recursive: true);
    state.writeAsStringSync('$prompt\n', mode: FileMode.append);
    return before;
  }
}

bool _truthy(Object? value) => switch (value) {
  null || false || '' || 0 => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> map => map.isNotEmpty,
  _ => true,
};
