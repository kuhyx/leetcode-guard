/// The due solve as a short list of steps, none longer than
/// [maxStepMinutes], so that any workday moves it on.
///
/// Display-only: a tick pays nothing, unlocks nothing and is read by no rule.
/// No step says anything about a problem's solution. No file or platform code
/// behind it, so that the phone and web app can draw it too.
library;

/// The longest any single step may take, in minutes (kuhy, 2026-12-29).
const maxStepMinutes = 15;

/// What to do when a step's time is up; spoken, never painted.
const stepStopRule = 'Stop then and write down where you are.';

/// One sitting.
class SolveStep {
  /// [title], at most [minutes] long.
  const new(this.title, [this.minutes = maxStepMinutes]);

  /// What to do.
  final String title;

  /// The worst case, in minutes.
  final int minutes;
}

/// The steps of a problem of [difficulty]; a harder one gets more sittings,
/// never longer ones, and an unknown one counts as Medium.
///
/// With [done] ticks there is always one more: a solve that is still due
/// after the whole list gets another sitting.
List<SolveStep> solveSteps(String difficulty, {int done = 0}) {
  final sittings = switch (difficulty) {
    'Easy' => 1,
    'Hard' => 3,
    _ => 2,
  };
  List<SolveStep> repeated(String title) => [
    for (var i = 1; i <= sittings; i++)
      SolveStep(sittings == 1 ? title : '$title, $i of $sittings'),
  ];
  final steps = [
    const SolveStep('Restate it, one example', 10),
    ...repeated('Find the idea'),
    const SolveStep('Write the plan', 10),
    ...repeated('Code the first half'),
    ...repeated('Code the rest'),
    const SolveStep('Test edge cases, submit'),
    const SolveStep('What went wrong', 10),
  ];
  final more = done - steps.length + 1;
  return [
    ...steps,
    for (var i = 1; i <= more; i++) SolveStep('Fix and submit, again $i'),
  ];
}

/// How many steps of each problem are ticked, in order from the first.
abstract interface class StepTicks {
  /// The ticks of [slug].
  int of(String slug);

  /// Keeps [done] ticks for [slug].
  void keep(String slug, int done);
}

/// [StepTicks] that last as long as the program: a demo's, and the base of
/// the kept ones.
class MemoryStepTicks implements StepTicks {
  /// Starts from [kept], a decoded file; anything that is no count is dropped.
  new([Object? kept]) {
    if (kept case final Map<String, Object?> map) {
      for (final MapEntry(:key, :value) in map.entries) {
        if (value is int && value > 0) counts[key] = value;
      }
    }
  }

  /// Slug to ticks; a problem with none is not in it.
  final counts = <String, int>{};

  @override
  int of(String slug) => counts[slug] ?? 0;

  @override
  void keep(String slug, int done) {
    if (done > 0) {
      counts[slug] = done;
    } else {
      counts.remove(slug);
    }
  }
}
