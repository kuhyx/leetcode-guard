/// Copies the coach's rules and toolbox from `coach/` into the app, for the
/// answers that the phone gives itself: `dart run tool/gen_coach_data.dart`.
/// `test/coach/phone/coach_data_test.dart` fails when the two drift.
library;

import 'dart:convert';
import 'dart:io';

/// Where the copies go.
const phoneFolder = 'lib/src/coach/phone';

String _file(String source, String name, String text) {
  if (text.contains("'''")) throw FormatException('$source holds three quotes');
  final raw = text.contains(RegExp(r'[\\$]')) ? 'r' : '';
  return '// Made by tool/gen_coach_data.dart from coach/$source: change it '
      'there.\n'
      '// The lines are as long as in the source.\n'
      "/// `coach/$source`, as the phone's coach reads it.\n"
      "const $name = $raw'''\n$text''';\n";
}

/// Each file to write, by its name in [phoneFolder].
Map<String, String> coachData(String coachFolder) {
  String read(String name) => File('$coachFolder/$name').readAsStringSync();
  final box = jsonDecode(read('toolbox.json'));
  return {
    'skill_text.dart': _file('SKILL.md', 'skillText', read('SKILL.md')),
    'toolbox_text.dart': _file(
      'toolbox.json',
      'toolboxText',
      '${jsonEncode(box)}\n',
    ),
  };
}

void main() {
  coachData('../coach').forEach((name, text) {
    File('$phoneFolder/$name').writeAsStringSync(text);
  });
}
