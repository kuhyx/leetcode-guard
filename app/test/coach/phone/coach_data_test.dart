import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/coach/toolbox.dart';
import 'package:leetcode_guard/src/coach/phone/toolbox_text.dart';

import '../../../tool/gen_coach_data.dart';

void main() {
  test('the phone has the same rules and toolbox as the PC', () {
    coachData('../coach').forEach((name, text) {
      expect(
        File('$phoneFolder/$name').readAsStringSync(),
        text,
        reason: 'run: dart run tool/gen_coach_data.dart',
      );
    });
    expect(typedToolbox(jsonDecode(toolboxText)).entries, isNotEmpty);
  });
}
