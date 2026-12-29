import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/data/prefs_step_ticks.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('ticks survive on the device; a broken value counts as none', () async {
    SharedPreferences.setMockInitialValues({kStepTicksKey: 'not json'});
    final first = await PrefsStepTicks.load();
    expect(first.of('two-sum'), 0);
    first.keep('two-sum', 2);
    expect((await PrefsStepTicks.load()).of('two-sum'), 2);
  });
}
