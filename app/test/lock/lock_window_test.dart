import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/lock/way_out.dart';

import '../guard/golden.dart';
import 'fake_screen.dart';
import 'window_bench.dart';

void main() {
  late List<String> log;
  late WindowBench bench;
  late LockWindow window;
  var told = 0;
  setUp(() {
    log = catchLog();
    bench = WindowBench();
    window = bench.window;
    told = 0;
    window.addListener(() => told++);
  });
  const text = StripText(needed: 2, earned: 1);

  test('shows the model, and a warning until the next one', () {
    final model = shown();
    window
      ..paint(model)
      ..warn('⚠');
    expect((window.model, window.warning), (model, '⚠'));
    window.paint(model);
    expect(window.warning, isNull);
    window.hooks = const WindowHooks(stop: 'x');
    expect(window.hooks.stop, 'x');
    expect(told, 4);
  });

  test('the strip is the window in the corner of the main monitor', () async {
    bench.screen.on = [small, big];
    expect(await window.resume(), isTrue);
    expect(window.monitors, [small, big]);
    window.strip(text);
    expect(window.stripText, isNull, reason: 'the lock is up');
    expect(await window.suspend(held: true), isTrue);
    window.strip(text);
    expect(window.stripText, text);
    expect(
      bench.screen.strip,
      Rect.fromLTWH(3504, 16, 320, stripHeight(text, const LockTheme(2160))),
    );
    window.strip(null);
    expect((window.stripText, bench.screen.shown), (null, false));
    final before = told;
    window.strip(null);
    expect(told, before);
    window.strip(text);
    await window.resume();
    expect(window.stripText, isNull);
  });

  test('without a main monitor the first one, without any none', () async {
    bench.screen.on = [small];
    window.strip(text);
    expect(bench.screen.strip!.right, small.area.right - 16);
    bench.screen.on = null;
    window.strip(text);
    expect(window.main, small, reason: 'X did not say: the last answer');
    bench.screen.on = [];
    window
      ..strip(null)
      ..strip(text);
    expect((window.main, window.stripText), (null, null));
  });

  test('one form at a time, gone once it is granted', () async {
    final granted = <String>[];
    window.openForm(freshTracker(), granted.add);
    final form = window.form!;
    window.openForm(freshTracker(), (_) => fail('a second form'));
    expect(window.form, same(form));
    form.typed[WayOutField.reason]!.text = 'ill';
    form.typed[WayOutField.onset]!.text = 'now';
    form.typed[WayOutField.description]!.text = 'x' * 120;
    expect(window.formOpen, isTrue);
    expect(form.submit(), isTrue);
    expect((granted.single, window.formOpen), ('ill', false));
    await pumpEventQueue();
  });

  test('closes once, and gives everything back first', () async {
    await window.resume();
    window
      ..close()
      ..close();
    await window.closed;
    expect(bench.closed, 1);
    expect(bench.screen.shown, isFalse);
    window.strip(text);
    expect(window.stripText, isNull);
    expect(await window.resume(), isFalse);
  });

  test('is closed even when saying so fails', () async {
    bench.stuck = true;
    window.close();
    await window.closed;
    expect(log.single, contains('the window closed with a failure'));
  });
}
