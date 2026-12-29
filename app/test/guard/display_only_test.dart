import 'dart:io';

import 'package:test/test.dart';

/// Read files anyone can edit, or show things only. A rule that decides,
/// charges or credits and reads one of them could be steered by editing a
/// file, so none may reach them, not even through another file.
const _displayOnly = {
  'attempt_model',
  'attempt_queries',
  'attempt_server',
  'attempt_store',
  'coach_files',
  'coach_grades',
  'coach_log',
  'coach_real',
  'coach_reviews',
  'coach_view',
  'delayed_gate',
  'delayed_plan',
  'delayed_seen',
  'delayed_sync',
  'delayed_view',
  'history_queries',
  'history_store',
  'postmortem_progress',
  'postmortem_rows',
  'postmortem_view',
  'profile',
  'profile_cache',
  'progress',
  'review_file_watch',
  'snapshot',
  'snapshot_files',
  'snapshot_lock',
  'snapshot_projection',
  'snapshot_push',
  'snapshot_rtdb',
  'snapshot_status',
  'solve_report',
  'solve_steps',
  'solve_times',
  'step_file',
  'theory',
  'tutor_held',
  'twins',
  'unit_view',
};

/// What decides, charges or credits. `review_due.dart` and `tutor_files.dart`
/// read signed files; `web_theory.dart` shows signed ones only.
const _deciders = {
  'balance',
  'day_cost',
  'debt',
  'difficulty',
  'difficulty_backfill',
  'difficulty_resolve',
  'gate',
  'gate_progress',
  'gate_today',
  'harvest',
  'ledger',
  'ledger_entry',
  'off_days',
  'phase',
  'phase_file',
  'review_clear_repair',
  'review_due',
  'solve_probe',
  'solved_today',
  'submission',
  'sync',
  'sync_records',
  'theory_bonus',
  'theory_poll',
  'tutor_files',
  'tutor_minutes',
  'web_theory',
};

/// They do both jobs: they decide first, then hand on what is shown. So they
/// reach the files above, but never read one themselves.
const _both = {'harvest_run', 'lock_work', 'tutor_task'};

final _import = RegExp(
  r"^(?:import|export)\s+'package:leetcode_guard/guard/([^']+)\.dart'",
  multiLine: true,
);

Set<String> _imports(String name) => {
  for (final match in _import.allMatches(
    File('lib/guard/$name.dart').readAsStringSync(),
  ))
    match[1]!,
};

Set<String> _reached(String name) {
  final seen = <String>{};
  final left = [name];
  while (left.isNotEmpty) {
    final next = left.removeLast();
    if (seen.add(next)) left.addAll(_imports(next));
  }
  return seen;
}

void main() {
  test('every file named here is there', () {
    for (final name in {..._displayOnly, ..._deciders, ..._both}) {
      expect(File('lib/guard/$name.dart').existsSync(), isTrue, reason: name);
    }
  });

  for (final name in _deciders) {
    test('$name never reaches a display-only file', () {
      expect(_reached(name).intersection(_displayOnly), isEmpty);
    });
  }

  for (final name in _both) {
    test('$name reads no display-only file itself', () {
      expect(_imports(name).intersection(_displayOnly), isEmpty);
    });
  }

  test('the coach relay never reaches what decides or charges', () {
    final relay = [
      for (final file in Directory('lib/guard/coach').listSync())
        if (file.uri.pathSegments.last case final name
            when name.startsWith('relay'))
          'coach/${name.replaceFirst('.dart', '')}',
    ];
    expect(relay, isNotEmpty);
    for (final name in relay) {
      expect(
        _reached(name).intersection({
          'balance',
          'debt',
          'gate',
          'gate_today',
          'harvest',
          'harvest_run',
          'lock_run',
          'phase',
          'sync',
        }),
        isEmpty,
        reason: name,
      );
    }
  });

  test('nothing that decides hears of what the phone answered', () {
    // The phone may answer and grade while the PC is away. All of that is
    // told, never judged: no file that decides, charges or credits may reach
    // it, and the guard never reads the app's own code (lib/src) at all.
    final decide = {..._deciders, ..._both, 'lock_run'};
    for (final name in decide.expand(_reached).toSet()) {
      expect(name, isNot(startsWith('coach/relay')), reason: name);
    }
    for (final file in Directory('lib/guard').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      expect(
        text,
        isNot(
          matches(
            RegExp(
              '^(?:import|export).*(?:/src/|phone_claude)',
              multiLine: true,
            ),
          ),
        ),
        reason: file.path,
      );
    }
  });

  test('nothing that decides names the snapshot file of the app', () {
    for (final name in _deciders.expand(_reached).toSet()) {
      final text = File('lib/guard/$name.dart').readAsStringSync();
      expect(text, isNot(contains('snapshot.json')), reason: name);
    }
  });

  test('every snapshot, profile and coach file is named here', () {
    final named = RegExp(r'^((?:snapshot|profile|coach_).*)\.dart$');
    for (final file in Directory('lib/guard').listSync()) {
      final match = named.firstMatch(file.uri.pathSegments.last);
      if (match != null) expect(_displayOnly, contains(match[1]));
    }
  });

  test('the ban sees through other files', () {
    expect(_reached('harvest_run'), containsAll(['twins', 'theory']));
    expect(_reached('phase'), containsAll(['curriculum', 'tutor_files']));
  });
}
