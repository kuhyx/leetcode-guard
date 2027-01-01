/// The lock is never swapped: the unit, its cgroup and the deploy say so.
///
/// 2026-11-22: the idle lock had 57 MB in swap, and with zram full its ticks
/// waited up to 1.7 s for the disk (c890f31a). `MemorySwapMax=0` keeps it in
/// RAM. A deploy never restarts the lock, so it also sets the limit on one that
/// runs, and looks that it took.
library;

import 'package:test/test.dart';

import '../support/deploy_box.dart';
import '../support/script_box.dart';

const _set =
    'systemctl --user set-property --runtime leetcode-guard.service '
    'MemorySwapMax=0';
const _noLock = {'FAKE_DEAD': 'leetcode-guard.service'};

void main() {
  late DeployBox box;
  setUp(() async => box = await DeployBox.make());

  test('the unit keeps the lock out of swap', () {
    final service = read('$repo/leetcode-guard.service')
        .split('[Service]')[1]
        .split('[Install]')
        .first;
    expect(
      service.split('\n').map((l) => l.trim()),
      contains('MemorySwapMax=0'),
    );
  });

  test('a lock that runs gets the limit without a restart', () async {
    final ended = await box.deploy();
    expect(ended.code, 0, reason: ended.err);
    expect(box.calls, contains(_set));
    expect(ended.err, contains('ok: lock is out of swap'));
  });

  test('a settled day has no lock to limit', () async {
    final ended = await box.deploy(env: _noLock);
    expect(ended.code, 0, reason: ended.err);
    expect(box.calls, isNot(contains(_set)));
  });

  test('a unit that lost the line is named, lock up or not', () async {
    final ended = await box.deploy(
      env: {..._noLock, 'FAKE_SWAP_MAX': 'infinity'},
    );
    expect(ended.code, isNot(0));
    expect(ended.err, contains('MemorySwapMax'));
  });

  test('a limit that did not reach the cgroup fails', () async {
    put('${box.home}/cgroup/lock/memory.swap.max', 'max\n');
    final ended = await box.deploy();
    expect(ended.code, isNot(0));
    expect(ended.err, contains('memory.swap.max'));
  });
}
