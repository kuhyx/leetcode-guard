import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/tutor_route.dart';

void main() {
  group('tutorRouteOf', () {
    test('is the reverse of tutorUri', () {
      for (final route in [
        '/review/s/m',
        '/learn/s/m',
        '/edit/s/m',
        '/review/a-b/c_d/e',
      ]) {
        expect(tutorRouteOf(tutorUri(route).toString()), route);
      }
    });

    test('refuses anything but a lesson, review or edit link', () {
      for (final url in [
        '',
        'kuhytutor://',
        'kuhytutor://settings',
        'kuhytutor://plan/s/m',
        'kuhytutor:/review/s/m',
        'kuhytutor:///review/s/m',
        'kuhytutor://evil.example/review/s/m',
        'kuhytutor://review/s/m?x=1',
        'kuhytutor://review/s/m#x',
        'kuhytutor://review/../m',
        'kuhytutor://review/s/m\n',
        'https://leetcode.com/problems/two-sum/',
        'xkuhytutor://review/s/m',
      ]) {
        expect(tutorRouteOf(url), isNull, reason: url);
      }
    });
  });
}
