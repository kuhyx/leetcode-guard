import 'package:leetcode_guard/guard/breakglass.dart';
import 'package:test/test.dart';

void main() {
  test('with the consoles off, the key is struck out as in Python', () {
    expect(breakglassLines(consoleOff: true), [
      '⌨ Ctrl+Alt+F2 ⊘',
      '▸ systemctl --user stop leetcode-guard.service',
      '↺ setxkbmap -option ""  ⚠',
    ]);
  });

  test('with the consoles on, it says the way there and back', () {
    expect(breakglassLines(consoleOff: false, stop: 'x'), [
      '⌨ Ctrl+Alt+F2',
      '▸ x',
      '↩ Ctrl+Alt+F1',
    ]);
  });
}
