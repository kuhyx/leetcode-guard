import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/hold/solve_probe.dart';

void main() {
  test('a list of rows gives their ids; an empty list is an answer too', () {
    expect(solvedIds('[{"id":"11"},{"id":"12"}]'), {'11', '12'});
    expect(solvedIds('[]'), isEmpty);
  });

  test('anything else is "cannot check", never "nothing solved"', () {
    for (final text in [
      'null', // signed out, or LeetCode's HTTP 200 with nulls
      '',
      '{"id":"11"}',
      '[{"id":11}]',
      '[{"id":"11"},{}]',
    ]) {
      expect(solvedIds(text), isNull, reason: text);
    }
  });

  test('the probe answers on the channel the app listens to', () {
    expect(kSolveProbe, contains('$kSolveChannel.postMessage('));
    expect(kSolveProbe, contains(r'query r($u: String!)'));
  });
}
