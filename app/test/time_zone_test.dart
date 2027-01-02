import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the tests run in Polish time, in winter and in summer', () {
    for (final (month, hours) in [(1, 1), (7, 2)]) {
      final noon = DateTime.utc(2026, month, 1, 12).toLocal();
      expect(noon.timeZoneOffset, Duration(hours: hours));
    }
  });
}
