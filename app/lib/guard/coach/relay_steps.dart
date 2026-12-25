/// The five-step state machine, derived from the session log
/// (`leetcode_coach/relay/steps.py`, contract 2-3).
///
/// Nothing about a step is held in memory, so a relay restart, the CLI writing
/// into the same file and the app all agree. Each step goes `locked -> open ->
/// passed | forced`; a `partial` or `fail` keeps it open and counts a try.
library;

import 'package:leetcode_guard/guard/coach/phase.dart';
import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The steps by number.
const stepNames = {
  1: 'constraint',
  2: 'requirements',
  3: 'toolbox',
  4: 'implement',
  5: 'postmortem',
};

/// Tries without a pass after which kuhy may continue.
const forceAfter = 3;

/// The step only an Accepted passes.
const implementStep = 4;

/// [value] as Python's `str()` writes a JSON scalar.
String pythonStr(Object? value) => switch (value) {
  null => 'None',
  true => 'True',
  false => 'False',
  final String text => text,
  final double number => pythonFloat(number),
  final List<Object?> list => '[${list.map(_repr).join(', ')}]',
  final Map<Object?, Object?> map => '{${map.entries.map(_pair).join(', ')}}',
  _ => '$value',
};

String _pair(MapEntry<Object?, Object?> e) =>
    '${_repr(e.key)}: ${_repr(e.value)}';

String _repr(Object? value) =>
    value is String ? pythonRepr(value) : pythonStr(value);

/// One step as the state shows it.
class Step {
  /// A step's derived facts.
  const new(this.n, this.status, this.attempts, this.last);

  /// 1 to 5.
  final int n;

  /// `locked`, `open`, `passed` or `forced`.
  final String status;

  /// Failed tries.
  final int attempts;

  /// The last graded try, or null.
  final Json? last;

  /// Passed or forced: the next step is open.
  bool get done => status == 'passed' || status == 'forced';

  /// Open, graded, and [forceAfter] tries without a pass.
  bool get canForce =>
      status == 'open' && n != implementStep && attempts >= forceAfter;
}

Json? _last(List<Json> grades) {
  final tried = grades.where((g) => g['forced'] != true);
  if (tried.isEmpty) return null;
  final g = tried.last;
  return {
    'grade': g['grade'],
    'feedback': g.containsKey('feedback') ? g['feedback'] : '',
    'via': g['via'],
    'at': g['at'],
  };
}

String _status(List<Json> grades, {required bool reachable}) {
  if (grades.any((g) => g['forced'] == true)) return 'forced';
  if (grades.any((g) => g['grade'] == 'pass')) return 'passed';
  return reachable ? 'open' : 'locked';
}

/// Every step of the session whose events these are.
List<Step> deriveSteps(List<Json> events) {
  final steps = <Step>[];
  var reachable = true;
  for (final n in stepNames.keys) {
    final grades = [
      for (final e in events)
        if (e['event'] == 'grade' && e['step'] == n) e,
    ];
    // Step 2 takes the CLI's count, so that both clients agree.
    final attempts = n == reqStep
        ? step2Attempts(events)
        : grades
              .where((g) => g['grade'] != 'pass' && g['forced'] != true)
              .length;
    final step = Step(
      n,
      _status(grades, reachable: reachable),
      attempts,
      _last(grades),
    );
    steps.add(step);
    reachable = step.done;
  }
  return steps;
}

/// The step kuhy is on, or null when every step is done.
Step? openStep(List<Step> steps) =>
    steps.where((s) => s.status == 'open').firstOrNull;

/// The coach's current hint rung (its last marker).
String? currentRung(List<Json> events) {
  final rungs = events.where((e) => e['event'] == 'rung');
  return rungs.isEmpty ? null : pythonStr(rungs.last['rung']);
}

/// Whether kuhy typed `reveal` in this session.
bool isRevealed(List<Json> events) => events.any((e) => e['event'] == 'reveal');

/// The step's row in the published state (section 3).
Json stepView(Step step, String? probe, int? probedAt) => {
  'n': step.n,
  'name': stepNames[step.n],
  'status': step.status,
  if (step.n == implementStep) ...{
    'probe': probe,
    'probed_at': probedAt,
  } else ...{
    'attempts': step.attempts,
    'can_force': step.canForce,
    'last': step.last,
  },
};
