/// The phone's and the web app's kept ticks, in `shared_preferences`.
///
/// Its own: the PC's ticks are not sent here, nor these to the PC.
library;

import 'dart:async';
import 'dart:convert';

import 'package:leetcode_guard/guard/solve_steps.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The preference the ticks are under.
const kStepTicksKey = 'solve_steps';

/// Ticks kept on this device.
class PrefsStepTicks extends MemoryStepTicks {
  new _(this._prefs, super.kept);

  final SharedPreferences _prefs;

  /// What was kept; a broken value counts as none.
  static Future<PrefsStepTicks> load() async {
    final prefs = await SharedPreferences.getInstance();
    Object? kept;
    try {
      kept = jsonDecode(prefs.getString(kStepTicksKey) ?? '{}');
    } on FormatException {
      kept = null;
    }
    return PrefsStepTicks._(prefs, kept);
  }

  @override
  void keep(String slug, int done) {
    super.keep(slug, done);
    unawaited(_prefs.setString(kStepTicksKey, jsonEncode(counts)));
  }
}
