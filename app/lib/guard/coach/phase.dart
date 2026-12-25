/// The req-before-code phase gate (`leetcode_coach/phase.py`): until a `req:`
/// list is accepted, a block that is code never reaches the coach model.
///
/// The state comes from the session log, not from memory, so it survives the
/// hand-over to the local model and a restart. The `code` event is written
/// BEFORE the block is sent: the Stop hook judges the reply to that very block.
library;

import 'package:leetcode_guard/guard/coach/session_log.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/guard/files.dart';

/// Incomplete lists after which code is let through anyway.
const maxLists = 3;

/// The app's step 2 (requirements) in `grade` events.
const reqStep = 2;

/// What a requirement check answered (`req_check.Check`): `pass`,
/// `incomplete` or `unverified`.
typedef ReqCheck = ({String verdict, List<String> missing, String via});

/// A screened block: what to send (null = refused) and a note for kuhy.
typedef Screened = ({String? sent, String note});

/// One problem's session log (`session_log.py`).
abstract interface class GateLog {
  /// Where it is (`log_path`).
  String get path;

  /// Writes one event (`append`).
  void append(String event, [Json fields]);

  /// This session's events (`current(read(path))`).
  List<Json> events();

  /// Whether a code block has been let through (`has_code`).
  bool hasCode();
}

/// What the gate asks of the other coach modules.
abstract interface class GateRules {
  /// `shape.is_sql`.
  bool isSql(String statement);

  /// `shape.check`.
  ReqCheck shapeCheck(String block);

  /// `req_check.check`.
  Future<ReqCheck> reqCheck(String statement, String block, Toolbox box);

  /// `req_check.looks_like_code`.
  Future<bool> looksLikeCode(String block);

  /// `gate_notes.req_note`.
  String reqNote(
    ReqCheck result,
    int tries, {
    required bool forced,
    required int limit,
    required Toolbox box,
  });

  /// `gate_notes.refusal`.
  String refusal(int tries, int limit, {required bool sql});

  /// `local_prompt.split_rung`.
  (String, String?) splitRung(String text);
}

/// `^` and `$` of Python's MULTILINE: only `\n` ends a line.
const _start = r'(?<![^\n])';
const _end = r'(?![^\n])';

final _reqLine = RegExp(
  '^$pySpace*req$pySpace*:',
  caseSensitive: false,
  unicode: true,
);
// `shape.SHAPE_RE`, here so that [regexVerdict] needs nothing (the Stop hook).
final _shapeLine = RegExp(
  '^$pySpace*shape$pySpace*:',
  caseSensitive: false,
  unicode: true,
);
final _strong = RegExp(
  '```|=>|$_start$pySpace*(?:function$pyBound|def$pySpace+$pyWord+'
  '$pySpace*\\(|class$pySpace+$pyWord+|(?:const|let|var)$pySpace+$pyWord+'
  '$pySpace*=|(?:for|while|if)$pySpace*\\(|#include|import$pySpace+$pyWord)'
  '|[;{]$pySpace*$_end|$_start$pySpace*\\}',
  unicode: true,
);
final _operator = RegExp(
  '$pyWord$pySpace*(?:[=!]==?|<=|>=|[-+*/%^&|]=|\\^|&&|\\|\\||<<|>>|%|=)'
  '$pySpace*$pyWord|$pyWord\\(|$pyWord\\[',
  unicode: true,
);

/// True for clear code, false for clear prose, null when it cannot tell.
bool? regexVerdict(String block) {
  if (_reqLine.hasMatch(block) || _shapeLine.hasMatch(block)) return false;
  if (_strong.hasMatch(block)) return true;
  return _operator.hasMatch(block) ? null : false;
}

/// Where the requirement phase stands.
class ReqState {
  /// The three facts the log holds.
  const new({
    required this.accepted,
    required this.forced,
    required this.tries,
  });

  /// A list passed, or the checker could not judge it.
  final bool accepted;

  /// Not accepted, but code is let through.
  final bool forced;

  /// Lists that came back incomplete.
  final int tries;

  /// Whether code may reach the coach.
  bool get open => accepted || forced;
}

Iterable<Json> _step2(List<Json> events) =>
    events.where((e) => e['event'] == 'grade' && e['step'] == reqStep);

/// Accepted on a pass or unverified check; forced after [maxLists] incompletes
/// or by the app's "continue anyway" on step 2.
ReqState reqState(List<Json> events) {
  final verdicts = [
    for (final e in events)
      if (e['event'] == 'req_check') e['verdict'],
  ];
  final tries = verdicts.where((v) => v == 'incomplete').length;
  final accepted = verdicts.contains('pass') || verdicts.contains('unverified');
  final pushed = _step2(events).any((e) => e['forced'] == true);
  return ReqState(
    accepted: accepted,
    forced: !accepted && (tries >= maxLists || pushed),
    tries: tries,
  );
}

/// Failed step-2 tries: incomplete lists plus the app's `fail` grades, which
/// never reach the checker. A force is not a try.
int step2Attempts(List<Json> events) =>
    reqState(events).tries +
    _step2(events)
        .where((e) => e['grade'] == 'fail' && e['forced'] != true)
        .length;

/// One problem's gate: its log, toolbox and (lazily fetched) statement.
class PhaseGate {
  /// A gate; [source] gives the statement when [known] does not.
  new({
    required this.log,
    required this.toolbox,
    required this.source,
    required this.rules,
    this.known,
  });

  /// The gate for [problem], whose statement is [fetch]ed when first needed;
  /// [slug] (`session_log.slug`) stands in when it cannot be.
  factory open(
    String problem, {
    required GateLog log,
    required Toolbox toolbox,
    required GateRules rules,
    required Future<String?> Function(String problem) fetch,
    required String Function(String problem) slug,
  }) => PhaseGate(
    log: log,
    toolbox: toolbox,
    rules: rules,
    source: () async {
      final text = await fetch(problem) ?? '';
      return text.isEmpty ? slug(problem) : text;
    },
  );

  /// The session log.
  final GateLog log;

  /// The operations a list is checked against.
  final Toolbox toolbox;

  /// Fetches the statement.
  final Future<String> Function() source;

  /// The other coach modules.
  final GateRules rules;

  /// The statement, once known.
  String? known;

  /// What a child process needs so that its hook reads [log].
  Map<String, String> get environment => {sessionLogVariable: log.path};

  /// The problem statement, fetched once on first use.
  Future<String> statement() async => known ??= await source();

  /// This session's log events.
  List<Json> events() => log.events();

  /// Whether a code block has been let through this session.
  bool codeSeen() => log.hasCode();

  /// Refuses, marks or passes [block]. [isCode] is a verdict the caller
  /// already reached, so that the model is not asked twice.
  Future<Screened> screen(String block, {bool? isCode}) async {
    final text = pyStrip(block);
    if (text.toLowerCase() == 'reveal') {
      log.append('reveal');
      return (sent: block, note: '');
    }
    if (_reqLine.hasMatch(text) || (_shapeLine.hasMatch(text) && await sql())) {
      return await _req(block);
    }
    final verdict =
        isCode ?? regexVerdict(text) ?? await rules.looksLikeCode(text);
    if (!verdict) return (sent: block, note: '');
    final state = reqState(events());
    if (!state.open) return (sent: null, note: await _refusal(state));
    log.append('code', {if (state.forced) 'req_incomplete': true});
    return (sent: block, note: '');
  }

  Future<Screened> _req(String block) async {
    log.append('req', {'text': pyStrip(block)});
    final result = await sql()
        ? rules.shapeCheck(block)
        : await rules.reqCheck(await statement(), block, toolbox);
    log.append('req_check', {
      'verdict': result.verdict,
      'missing': result.missing,
      'via': result.via,
    });
    final state = reqState(events());
    var tag = result.verdict;
    if (result.missing.isNotEmpty) {
      tag += '; missing properties: ${result.missing.join(', ')}';
    }
    final note = rules.reqNote(
      result,
      state.tries,
      forced: state.forced,
      limit: maxLists,
      box: toolbox,
    );
    return (sent: '$block\n\n[req check: $tag]', note: note);
  }

  /// The line a refused code block gets now (the relay's `note`).
  Future<String> refusalNote() => _refusal(reqState(events()));

  /// Whether this is a SQL problem (an unfetched statement counts as not).
  Future<bool> sql() async => rules.isSql(await statement());

  Future<String> _refusal(ReqState state) async =>
      rules.refusal(state.tries, maxLists, sql: await sql());

  /// Logs the reply's rung marker and returns the reply without it.
  String afterReply(String text) {
    final (clean, rung) = rules.splitRung(text);
    if (rung != null) log.append('rung', {'rung': rung});
    return clean;
  }

  /// Toolbox entries [reply] names too early (the local path's bounce).
  List<String> leaks(String reply, List<String> userTexts) {
    if (userTexts.any((t) => pyStrip(t) == 'reveal') || codeSeen()) return [];
    return leakedNames(reply, userTexts, toolbox);
  }
}
