import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/strip_dots.dart';
import 'package:leetcode_guard/lock/vt_switch.dart';
import 'package:leetcode_guard/lock/way_out.dart';
import 'package:leetcode_guard/lock/x_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../guard/golden.dart';
import 'window_bench.dart';

void main() {
  late List<String> log;
  setUp(() => log = catchLog());

  test('a program that fails or is not there prints nothing', () async {
    expect(await printed('echo', ['hi']), 'hi\n');
    expect(log, isEmpty);
    expect(await printed('false', []), isNull);
    expect(log.single, startsWith('false [] ended with 1'));
  });

  test('windows that ask for a password', () {
    expect(isPrompt(['x', 'Pinentry-gtk-2']), isTrue);
    expect(isPrompt(['gcr-prompter']), isTrue);
    expect(isPrompt(['ssh-askpass-fullscreen']), isTrue);
    expect(isPrompt(['firefox', 'my-lxpolkit']), isFalse);
  });

  test('a monitor in the log reads as xrandr writes it', () {
    const left = (
      name: 'DP-1',
      area: Rect.fromLTWH(2560, 0, 1920, 1080),
      primary: false,
    );
    expect(monitorText(left), 'DP-1 1920x1080+2560+0');
  });

  test('a low monitor gets smaller type, but never below 11', () {
    const colour = Color(0xFF000000);
    expect(const LockTheme(1080).title(colour).fontSize, 24);
    expect(const LockTheme(767).title(colour).fontSize, 17);
    expect(const LockTheme(600).caption(colour).fontSize, 11);
    expect(const LockTheme(768).md, 16);
    expect(const LockTheme(600).md, 11);
  });

  test('dots: centred, wrapped, smaller when there are many', () {
    expect(dotGrid(0, 0, width: 320).spots, isEmpty);
    final two = dotGrid(1, 1, width: 320);
    expect(two.diameter, 26);
    expect(two.filled, 1);
    expect(two.height, 30);
    expect(two.spots, const [Offset(127, 2), Offset(166, 2)]);
    final many = dotGrid(10, 50, width: 320);
    expect(many.spots, hasLength(60));
    expect(many.diameter, lessThan(26));
    expect(many.height, lessThanOrEqualTo(104));
    for (final spot in many.spots) {
      expect(spot.dx, greaterThanOrEqualTo(12));
      expect(spot.dx + many.diameter, lessThanOrEqualTo(308));
    }
    // Far too many: the smallest dots, and the grid grows instead.
    final flood = dotGrid(0, 400, width: 320);
    expect(flood.diameter, 8);
    expect(flood.height, greaterThan(104));
  });

  group('way out', () {
    late EscapeTracker tracker;
    late WayOut form;
    final granted = <String>[];
    setUp(() {
      granted.clear();
      tracker = freshTracker();
      form = WayOut(tracker, granted.add, now: () => goldenNow);
      addTearDown(form.dispose);
    });
    void type(WayOutField field, String text) => form.typed[field]!.text = text;

    test('names the first field that is not good enough', () {
      expect(form.submit(), isFalse);
      expect((form.refused, form.failed), (WayOutField.reason, true));
      type(WayOutField.reason, ' ill ');
      expect(form.submit(), isFalse);
      expect(form.refused, WayOutField.onset);
      type(WayOutField.onset, 'today');
      type(WayOutField.description, '${'x' * 119}  ');
      expect(form.submit(), isFalse);
      expect(form.refused, WayOutField.description);
      expect((form.written, form.enough), (119, false));
      expect(granted, isEmpty);
      expect(tracker.reasons, isEmpty);
      expect(log.last, contains('119/120'));
    });

    test('writes a good one down once and shows it next time', () {
      expect(form.budget, '⎋  ○  │  ○○○  │  0/10');
      expect(form.recent, isEmpty);
      type(WayOutField.reason, ' ill ');
      type(WayOutField.onset, 'today');
      type(WayOutField.description, 'ż' * 130);
      expect(form.submit(), isTrue);
      expect(granted, ['ill']);
      expect(tracker.reasons.single['severity'], 1);
      expect(form.budget, '⎋  ●  │  ●○○  │  1/10');
      expect(form.recent, '2026-12-24  ill: ${'ż' * 120}');
    });

    test('stays when it cannot be written down', () {
      final stuck = EscapeTracker(guardEscape, '/proc/no/file', goldenKey);
      form = WayOut(stuck, granted.add, now: () => goldenNow);
      type(WayOutField.reason, 'ill');
      type(WayOutField.onset, 'today');
      type(WayOutField.description, 'x' * 120);
      expect(form.submit(), isFalse);
      expect((form.refused, form.failed), (null, true));
      expect(granted, isEmpty);
    });
  });
}
