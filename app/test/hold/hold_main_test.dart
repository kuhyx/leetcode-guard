import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/hold_commands.dart';
import 'package:leetcode_guard/hold/hold_main.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

import 'fake_i3.dart';

const _kUrl = 'https://leetcode.com/problems/two-sum/';

void main() {
  late FakeI3 i3;
  late List<String> log;
  late StreamController<List<int>> input;
  late StreamController<void> signals;
  late Directory scratch;

  tearDown(() => scratch.deleteSync(recursive: true));
  setUp(() {
    scratch = Directory.systemTemp.createTempSync('hold');
    i3 = FakeI3();
    log = [];
    input = StreamController();
    signals = StreamController();
  });

  Future<int> run(List<String> args, {bool xterm = true}) => holdMain(
    args,
    env: {'HOME': scratch.path},
    input: input.stream,
    signals: signals.stream,
    log: log.add,
    i3: i3.client,
    start: (program, args) async {
      if (args.contains('--route')) {
        i3.open('Tutor', kTutorClass);
        return FakeProcess();
      }
      if (args.contains('--class=$kSearchClass')) {
        i3.open('DuckDuckGo', kSearchClass);
        return FakeProcess();
      }
      final coach = args.contains(kCoachClass);
      if (coach && !xterm) throw ProcessException(program, args, 'missing');
      i3.open(
        coach ? 'Claude' : 'Two Sum - LeetCode',
        coach ? kCoachClass : 'Helium',
      );
      return FakeProcess();
    },
  );

  Future<void> until(bool Function() met) async {
    for (var i = 0; i < 5000 && !met(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      i3.events.say('{}'); // i3 reports every change
    }
    expect(met(), true, reason: '$log');
  }

  test('--check says whether the config has the mode', () async {
    expect(await run(['--check']), 0);
    i3.modes = ['default'];
    expect(await run(['--check']), 3);
    i3.down = true;
    expect(await run(['--check']), 5);
    expect(log.single, contains('no socket'));
  });

  test('anything else is a usage error', () async {
    expect(await run([]), kUsage);
    expect(await run(['--url']), kUsage);
  });

  test('ends when the lock lets go of the pipe', () async {
    final code = run(['--url', _kUrl]);
    await until(() => i3.held);
    await input.close();
    expect(await code, 0);
    expect(i3.mode, 'default');
    expect(log.last, contains('stopped'));
  });

  test('--tutor holds the tutor alone', () async {
    final code = run(['--tutor', '/learn/ts/arrays']);
    await until(() => i3.full.isNotEmpty);
    expect(i3.windows.single.wmClass, kTutorClass);
    expect(i3.mode, kHoldMode);
    await input.close();
    expect(await code, 0);
  });

  test("the tutor's home page is taken from an open tutor", () async {
    final open = i3.open('Tutor', kTutorClass);
    final code = run(['--tutor', kTutorHome]);
    await until(() => i3.full.contains(open.id));
    expect(i3.windows.single, open);
    signals.add(null);
    expect(await code, 0);
  });

  test('a line on the pipe turns to the extra tab', () async {
    final code = run(['--url', _kUrl]);
    await until(() => i3.held);
    input.add(utf8.encode('other\n$kTurnTab\n'));
    await until(
      () =>
          i3.held &&
          i3.windows.first.wmClass == kSearchClass &&
          i3.windows.last.workspace == kAsideWorkspace,
    );
    signals.add(null);
    expect(await code, 0);
  });

  test('no place for its files: said, and no extra tab', () async {
    File('${scratch.path}/.local').createSync();
    final code = run(['--url', _kUrl]);
    await until(() => i3.held);
    input.add(utf8.encode('$kTurnTab\n'));
    await until(() => log.isNotEmpty);
    expect(log.single, contains('no extra tab'));
    expect(i3.windows, hasLength(2));
    signals.add(null);
    expect(await code, 0);
  });

  test('ends on a signal, also on a second one', () async {
    final code = run(['--url', _kUrl]);
    await until(() => i3.held);
    signals
      ..add(null)
      ..add(null);
    expect(await code, 0);
  });

  test('a program that does not start is logged, the page stays', () async {
    final code = run(['--url', _kUrl], xterm: false);
    await until(() => log.isNotEmpty);
    expect(log.first, contains('missing'));
    signals.add(null);
    expect(await code, 0);
  });

  test('without a fake it asks the i3 of the environment', () async {
    // No arguments: the usage line, so the live i3 gets no question.
    final code = await holdMain(
      [],
      env: const {},
      input: input.stream,
      signals: signals.stream,
      log: log.add,
    );
    expect(code, kUsage);
  });
}
