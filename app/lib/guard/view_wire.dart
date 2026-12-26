/// The lock's screen as JSON and back: the PC writes what its window draws,
/// the phone draws it with the same widgets.
///
/// Display-only. The status line is left out: it is the time of the PC's last
/// probe, which would change the snapshot on every read.
library;

import 'package:leetcode_guard/guard/view_data.dart';

/// [model] as `status.lock.view`.
Map<String, Object?> viewToJson(ViewModel model) {
  final ViewModel(:screen) = model;
  return {
    'headline': model.headline,
    'balance_line': model.balanceLine,
    'notes': model.notes,
    'unlocked': model.unlocked,
    'phase': screen.phase.name,
    'unit': screen.unit,
    'unit_bar': screen.unitBar,
    'rework': switch (screen.rework) {
      final target? => [target.$1, target.$2],
      null => null,
    },
    'card': switch (screen.card) {
      final card? => {
        'title': card.title,
        'ready_mark': card.readyMark,
        'counts': card.counts,
        'fraction': card.fraction,
        'rate': card.rate,
        'button': card.button,
        'route': card.route,
      },
      null => null,
    },
    'problems': [
      for (final line in model.problems)
        {
          'label': line.label,
          'url': line.url,
          'slug': line.slug,
          'mark': line.mark,
          'difficulty': line.difficulty,
        },
    ],
  };
}

/// The screen [json] holds, or null when it is not one.
ViewModel? viewFromJson(Object? json) {
  if (json case {
    'headline': final String headline,
    'balance_line': final String balanceLine,
    'notes': final List<Object?> notes,
    'unlocked': final bool unlocked,
    'phase': final String phase,
    'unit': final String unit,
    'unit_bar': final String unitBar,
    'problems': final List<Object?> problems,
  }) {
    return ViewModel(
      headline: headline,
      balanceLine: balanceLine,
      statusLine: '',
      notes: [...notes.whereType<String>()],
      unlocked: unlocked,
      showEscape: false,
      problems: [for (final row in problems) ?_line(row)],
      screen: PhaseScreen(
        phase: Phase.values.asNameMap()[phase] ?? Phase.none,
        unit: unit,
        unitBar: unitBar,
        rework: switch (json['rework']) {
          [final String subject, final String module] => (subject, module),
          _ => null,
        },
        card: _card(json['card']),
      ),
    );
  }
  return null;
}

ProblemLine? _line(Object? json) => switch (json) {
  {
    'label': final String label,
    'url': final String url,
    'slug': final String slug,
    'mark': final String mark,
    'difficulty': final String difficulty,
  } =>
    ProblemLine(
      label: label,
      url: url,
      slug: slug,
      mark: mark,
      difficulty: difficulty,
    ),
  _ => null,
};

TheoryCard? _card(Object? json) => switch (json) {
  {
    'title': final String title,
    'ready_mark': final String readyMark,
    'counts': final String counts,
    'rate': final String rate,
    'button': final String button,
  } =>
    TheoryCard(
      title: title,
      readyMark: readyMark,
      counts: counts,
      rate: rate,
      button: button,
      fraction: switch (json['fraction']) {
        final num n => n.toDouble(),
        _ => null,
      },
      route: switch (json['route']) {
        final String route => route,
        _ => null,
      },
    ),
  _ => null,
};
