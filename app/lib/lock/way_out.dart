/// The form that asks for a written reason before a way out
/// (`_escape_flow.py`, `_escape_form.py`): what is typed, and what a press on
/// submit does. Drawn by `escape_form.dart`.
library;

import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';

/// The fields, in the order they are checked.
enum WayOutField {
  /// What is wrong.
  reason,

  /// Since when.
  onset,

  /// The long explanation.
  description,
}

/// One open form. Every monitor draws the same one, and no repaint of the
/// lock touches it, so typed text is never lost.
class WayOut extends ChangeNotifier {
  /// By the rules of [tracker]; [onGranted] gets the reason once it is
  /// written down.
  new(this.tracker, this.onGranted, {this.now = DateTime.now});

  /// The limits and the uses so far.
  final EscapeTracker tracker;

  /// Lets the user out.
  final void Function(String reason) onGranted;

  /// The clock.
  final DateTime Function() now;

  /// What is typed in each field.
  final Map<WayOutField, TextEditingController> typed = {
    for (final field in WayOutField.values) field: TextEditingController(),
  };

  /// The field the last press was refused for.
  WayOutField? get refused => _refused;
  WayOutField? _refused;

  /// Whether the last press got nowhere.
  bool get failed => _failed;
  bool _failed = false;

  String _text(WayOutField field) => typed[field]!.text.trim();

  /// How long the explanation is.
  int get written => _text(WayOutField.description).runes.length;

  /// Whether that is long enough.
  bool get enough => written >= EscapePolicy.reasonLength;

  /// Uses in a week, a month and a quarter: `⎋  ●  │  ●○○  │  2/10`.
  String get budget {
    final today = utcDay(now());
    final policy = tracker.policy;
    final groups = [
      for (final (days, cap) in [
        (7, policy.perWeek),
        (30, policy.perMonth),
        (90, policy.perQuarter),
      ])
        _uses(min(tracker.count(days, today: today), cap), cap),
    ];
    return '${Glyph.escape}  ${groups.join(Glyph.sep)}';
  }

  static String _uses(int used, int cap) =>
      cap > dotCap ? '$used/$cap' : '●' * used + Glyph.owed * (cap - used);

  /// The last reasons in his own words, one per line.
  String get recent =>
      [for (final entry in tracker.recent) _shown(entry)].join('\n');

  static String _shown(Json entry) {
    final description = '${entry['description'] ?? ''}'.runes.take(120);
    return '${entry['date'] ?? ''}  ${entry['reason'] ?? ''}: '
        '${String.fromCharCodes(description)}';
  }

  /// Checks what is typed and writes it down. Whether he is let out.
  bool submit() {
    final draft = (
      reason: _text(WayOutField.reason),
      onset: _text(WayOutField.onset),
      severity: 1,
      description: _text(WayOutField.description),
    );
    final complaint = EscapeTracker.complaint(draft);
    if (complaint != null) {
      // The sentence goes to the log; the form shows which field.
      guardLog('escape form refused: $complaint');
      return _refuse(
        draft.reason.isEmpty
            ? WayOutField.reason
            : draft.onset.isEmpty
            ? WayOutField.onset
            : WayOutField.description,
      );
    }
    if (!tracker.record(draft, today: utcDay(now()))) {
      guardLog('failed to record an escape-hatch use');
      return _refuse(null);
    }
    guardLog('escape hatch used: ${draft.reason}');
    onGranted(draft.reason);
    return true;
  }

  bool _refuse(WayOutField? field) {
    _refused = field;
    _failed = true;
    notifyListeners();
    return false;
  }

  @override
  void dispose() {
    for (final field in typed.values) {
      field.dispose();
    }
    super.dispose();
  }
}
