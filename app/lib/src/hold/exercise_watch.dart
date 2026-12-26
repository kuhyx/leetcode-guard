/// Watches an open problem on the phone for a new solve.
///
/// It only watches: the phone is never held or locked, only the PC is.
library;

import 'package:flutter/foundation.dart';

/// The time between two checks.
const kProbeEvery = Duration(seconds: 15);

/// Follows one problem page from its first check to its first new solve.
class ExerciseWatch extends ChangeNotifier {
  Set<String>? _before;
  bool _solved = false;

  /// Whether a new solve landed, so there is nothing left to check.
  bool get solved => _solved;

  /// LeetCode replied with the solved [ids]; null: it could not say.
  void answered(Set<String>? ids) {
    if (ids == null || _solved) return;
    final before = _before ??= ids;
    if (ids.difference(before).isEmpty) return;
    _solved = true;
    notifyListeners();
  }
}
