import 'dart:io';

import 'package:leetcode_guard/guard/shipped.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

void main() {
  test('the copy a program belongs to', () {
    final root = tempHome().home;
    put('$root/share/curriculum.json', '{}');
    final shipped = Shipped.around('$root/cli/bin/leetcode_guard');
    expect(shipped.root, root);
    expect(shipped.cli, '$root/cli/bin/leetcode_guard');
    expect(shipped.hold, '$root/hold/bin/exercise_hold');
    expect(shipped.clusters, '$root/share/clusters.json');
    expect(shipped.coachFolder, '$root/share');
    expect(shipped.skeletons, '$root/share/skeletons');

    final home = tempHome();
    final paths = shipped.paths(home);
    expect(File(paths.delayed.curriculum).existsSync(), isTrue);
    expect(paths.delayed.checks, '$root/share/delayed_checks.json');
    expect(paths.delayed.tutor, home.tutor);
    expect(paths.phase, home.phase);
  });

  test('a copy without its data still gives paths', () {
    final log = catchLog();
    final shipped = Shipped.around('/no/such/copy/lock/leetcode_guard');
    expect(shipped.root, '/no/such/copy');
    expect(log.single, contains('broken install'));
  });
}
