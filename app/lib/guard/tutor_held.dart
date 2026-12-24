/// Which cards keep a tutor module from being done (`_tutor_held.py`).
///
/// The tutor says so itself in `module_held.json`; what counts as a review is
/// its rule and is not copied here. The file is not signed, so **it is only
/// ever shown**: it gives the lock its counts and says where the learn button
/// goes. When it cannot be read, the lock shows neither, and never "nothing
/// held".
library;

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';

/// The file's name in the tutor's folder.
const heldFile = 'module_held.json';

/// What the learn button opens.
enum Step {
  /// A lesson.
  learn,

  /// The reviews.
  review,

  /// One card, to be corrected.
  edit,
}

/// The cards that hold one module, each list in the tutor's order.
class Held {
  /// Holds nothing unless told so.
  const new({
    this.untaught = const [],
    this.unreviewed = const [],
    this.flagged = const [],
  });

  /// Not taught yet.
  final List<String> untaught;

  /// Taught, but with no review.
  final List<String> unreviewed;

  /// Taught with no review, and marked as wrong.
  final List<String> flagged;

  /// The modules of [subject] that hold something, by name. Null when it
  /// cannot be read; one bad module is enough for that, because half a file
  /// could send the button to the wrong place.
  static Map<String, Held>? read(TutorFiles tutor, String subject) {
    // A tutor from before this file has none, and each repaint asks.
    if (!tutor.has(heldFile)) return null;
    final json = tutor.readJson(heldFile);
    if (json == null) return null;
    if (json case {'version': 1, 'subjects': final Map<String, Object?> all}) {
      final modules = all.containsKey(subject)
          ? all[subject]
          : const <String, Object?>{};
      if (modules is Map<String, Object?>) {
        final held = {
          for (final MapEntry(:key, :value) in modules.entries)
            key: _parse(value),
        };
        if (!held.containsValue(null)) return held.cast();
      }
    }
    guardLog('tutor file $heldFile has a bad shape for $subject');
    return null;
  }

  static Held? _parse(Object? json) {
    if (json is! Map<String, Object?>) return null;
    List<String>? ids(String name) {
      final value = json.containsKey(name) ? json[name] : const <String>[];
      return value is List && value.every((id) => id is String)
          ? value.cast<String>()
          : null;
    }

    final lists = (ids('untaught'), ids('unreviewed'), ids('flagged'));
    return switch (lists) {
      (final untaught?, final unreviewed?, final flagged?) => Held(
        untaught: untaught,
        unreviewed: unreviewed,
        flagged: flagged,
      ),
      _ => null,
    };
  }

  /// What the button does for this module, and the card to correct. A lesson
  /// comes before a review, which a card not taught cannot have; a marked card
  /// is the one thing the reviews never show.
  (Step, String?) get step => switch (this) {
    Held(untaught: [_, ...]) => (Step.learn, null),
    Held(unreviewed: [_, ...]) => (Step.review, null),
    Held(flagged: [final card, ...]) => (Step.edit, card),
    _ => (Step.learn, null),
  };

  /// How many cards of [modules] lack a review, and how many are marked.
  static ({int unreviewed, int flagged}) counts(
    Map<String, Held> held,
    Iterable<String> modules,
  ) {
    final found = [for (final module in modules) ?held[module]];
    return (
      unreviewed: found.fold(0, (sum, one) => sum + one.unreviewed.length),
      flagged: found.fold(0, (sum, one) => sum + one.flagged.length),
    );
  }
}
