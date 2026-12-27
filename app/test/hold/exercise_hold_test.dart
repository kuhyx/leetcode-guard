import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/exercise_hold.dart';
import 'package:leetcode_guard/hold/hold_commands.dart';
import 'package:leetcode_guard/hold/hold_plan.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

import 'fake_i3.dart';

const _kPage = 'Two Sum - LeetCode - Helium';

/// A hold on a fake i3; every look is one second of its clock.
class Bench {
  new({
    this.pageTitle = _kPage,
    this.coachComes = true,
    this.extraComes = true,
    this.clock = true,
  }) {
    hold = ExerciseHold(
      i3: i3.client,
      page: () async {
        pages++;
        if (pageTitle case final title?) i3.open(title, 'Helium');
        return () {};
      },
      coach: () async {
        coaches++;
        if (coachComes) i3.open('Claude', kCoachClass);
        return () => coachEnded++;
      },
      extra: () async {
        extras++;
        if (extraComes) i3.open('DuckDuckGo', kSearchClass);
        return () => extraEnded++;
      },
      log: log.add,
      now: clock ? () => Duration(seconds: seconds++) : null,
      look: const Duration(milliseconds: 1),
    );
  }

  final String? pageTitle;
  final bool coachComes;
  final bool extraComes;
  final bool clock;
  final i3 = FakeI3();
  final log = <String>[];
  final stop = Completer<void>();
  late final ExerciseHold hold;
  late final Future<HoldEnd> end;
  int seconds = 0;
  int pages = 0;
  int coaches = 0;
  int coachEnded = 0;
  int extras = 0;
  int extraEnded = 0;

  void run() => end = hold.run(stop.future);

  Future<void> until(bool Function() met) async {
    for (var i = 0; i < 2000 && !met(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(met(), true, reason: '${i3.commands.reversed.take(12)}');
  }

  Desktop named(String wmClass) =>
      i3.windows.lastWhere((window) => window.wmClass == wmClass);
}

void main() {
  test('takes the screen, keeps it, and gives it back', () async {
    final bench = Bench(clock: false);
    final editor = bench.i3.open('Editor', 'Code');
    bench.run();
    await bench.until(() => bench.i3.held);
    expect(editor.workspace, '1');

    bench.i3.mode = 'default'; // i3-msg reload
    bench.i3.events.say('{"change":"reload"}');
    await bench.until(() => bench.i3.held);

    final stranger = bench.i3.open('YouTube', 'Firefox');
    await bench.until(() => stranger.workspace == 'held' && bench.i3.held);

    bench.stop.complete();
    expect(await bench.end, HoldEnd.stopped);
    expect(bench.i3.mode, 'default');
    expect(bench.i3.full, isEmpty);
    // The editor has 1, so the page is on 2, and no `exercise` is left.
    expect((bench.i3.workspace, bench.named('Helium').workspace), ('2', '2'));
    expect(bench.coachEnded, 1);
    expect(bench.i3.events.killed, true);
    expect(bench.log, isEmpty);
  });

  test('a closed page or Claude opens again, as often as it takes', () async {
    final bench = Bench()..run();
    await bench.until(() => bench.i3.held);
    for (var round = 2; round < 6; round++) {
      bench.i3.close(bench.named('Helium'));
      await bench.until(() => bench.pages == round && bench.i3.held);
    }
    bench.seconds += 60;
    bench.i3.close(bench.named(kCoachClass));
    await bench.until(() => bench.coaches == 2 && bench.i3.held);
    bench.stop.complete();
    expect(await bench.end, HoldEnd.stopped);
  });

  test('a page from before is not the one asked for', () async {
    final bench = Bench();
    final old = bench.i3.open(_kPage, 'Helium');
    bench.run();
    await bench.until(() => bench.i3.held);
    expect((bench.pages, old.workspace), (1, '1'));
    bench.stop.complete();
    await bench.end;
  });

  test('no mode in the config: nothing is touched', () async {
    final bench = Bench()
      ..i3.modes = ['default']
      ..run();
    expect(await bench.end, HoldEnd.noMode);
    expect(bench.pages, 0);
    expect(bench.i3.commands, isEmpty);
  });

  test('a page that never comes gives the PC back', () async {
    final bench = Bench(pageTitle: null)..run();
    expect(await bench.end, HoldEnd.noPage);
    expect(bench.pages, 2);
    expect(bench.i3.mode, 'default');
  });

  test('without Claude the page is held alone', () async {
    final bench = Bench(coachComes: false)..run();
    await bench.until(() => bench.coaches == 3);
    bench.seconds += 60;
    final page = bench.named('Helium');
    await bench.until(() => bench.i3.full.contains(page.id));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bench.coaches, 3);
    bench.stop.complete();
    expect(await bench.end, HoldEnd.stopped);
  });

  test('one missed answer is a hiccup, five in a row the end', () async {
    final bench = Bench()..run();
    await bench.until(() => bench.i3.held);
    bench.i3.down = true;
    await bench.until(() => bench.log.isNotEmpty);
    bench.i3.down = false;
    final looks = bench.seconds;
    await bench.until(() => bench.seconds > looks + 2);
    bench.i3.down = true;
    expect(await bench.end, HoldEnd.noDesktop);
    expect(bench.log.last, contains('may still be held'));
  });

  group('the extra tab', () {
    const ctrlT =
        '{"change":"run","binding":'
        '{"command":"nop","event_state_mask":["ctrl"],"symbol":"t"}}';

    /// Whether [front] is held next to Claude and [behind] waits aside.
    bool turned(Bench bench, String front, String behind) =>
        bench.i3.held &&
        bench.i3.windows.any((window) => window.wmClass == front) &&
        bench.named(front).workspace == kHoldWorkspace &&
        bench.named(behind).workspace == kAsideWorkspace &&
        bench.i3.focused == bench.named(front).id &&
        bench.i3.windows.indexOf(bench.named(front)) <
            bench.i3.windows.indexOf(bench.named(kCoachClass));

    test('Ctrl+T opens it once, then turns between the two', () async {
      final bench = Bench()..run();
      await bench.until(() => bench.i3.held);
      expect(bench.extras, 0);
      for (var round = 0; round < 3; round++) {
        bench.i3.events.say(ctrlT);
        await bench.until(() => turned(bench, kSearchClass, 'Helium'));
        bench.i3.events.say(ctrlT);
        await bench.until(() => turned(bench, 'Helium', kSearchClass));
      }
      expect(bench.extras, 1);
      bench.hold.turnTab();
      await bench.until(() => turned(bench, kSearchClass, 'Helium'));
      bench.stop.complete();
      await bench.end;
      expect(bench.extraEnded, 1);
      expect(bench.named('Helium').workspace, bench.i3.workspace);
      expect(bench.i3.workspace, '1');
    });

    test('closing it brings LeetCode back; the next press opens it', () async {
      final bench = Bench()..run();
      await bench.until(() => bench.i3.held);
      for (var round = 1; round < 3; round++) {
        bench.hold.turnTab();
        await bench.until(() => turned(bench, kSearchClass, 'Helium'));
        expect(bench.extras, round);
        final (tab, page) = (bench.named(kSearchClass), bench.named('Helium'));
        bench.i3.close(tab);
        await bench.until(
          () =>
              bench.i3.held &&
              page.workspace == kHoldWorkspace &&
              bench.i3.windows.first == page,
        );
      }
      expect(bench.pages, 1);
      bench.stop.complete();
      await bench.end;
    });

    test('it does not open: said once, and LeetCode stays', () async {
      final bench = Bench(extraComes: false)..run();
      await bench.until(() => bench.i3.held);
      for (var round = 1; round < 3; round++) {
        bench.hold.turnTab();
        await bench.until(() => bench.log.length == round);
        expect(bench.extras, round);
        expect(bench.log.last, contains('extra tab did not open'));
        expect(bench.i3.held, true);
      }
      bench.stop.complete();
      await bench.end;
    });
  });

  group('the tutor', () {
    late FakeI3 i3;
    late Completer<void> stop;
    late int starts;
    setUp(() {
      i3 = FakeI3();
      stop = Completer();
      starts = 0;
    });

    Future<HoldEnd> hold(void Function() opened, {bool adopt = false}) =>
        ExerciseHold.tutor(
          i3: i3.client,
          tutor: () async {
            starts++;
            opened();
            return () {};
          },
          log: fail,
          adopt: adopt,
          look: const Duration(milliseconds: 1),
        ).run(stop.future);

    Future<void> until(bool Function() met) async {
      for (var i = 0; i < 2000 && !met(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(met(), true, reason: '${i3.commands.reversed.take(12)}');
    }

    test('fills the screen alone and opens again when closed', () async {
      final end = hold(() => i3.open('Tutor', kTutorClass));
      await until(() => i3.full.contains(i3.windows.firstOrNull?.id));
      expect((starts, i3.workspace), (1, 'exercise'));
      i3.close(i3.windows.single);
      await until(() => starts == 2 && i3.full.isNotEmpty);
      stop.complete();
      expect(await end, HoldEnd.stopped);
      expect((i3.mode, i3.full.length), ('default', 0));
    });

    test('an open tutor gets the route; the new window goes', () async {
      final short = <Desktop>[];
      final open = i3.open('Tutor', kTutorClass);
      final end = hold(() => short.add(i3.open('Tutor', kTutorClass)));
      await until(() => i3.full.isNotEmpty);
      expect(starts, 1);
      i3.close(short.single);
      await until(() => i3.full.contains(open.id));
      expect((starts, open.workspace), (1, 'exercise'));
      stop.complete();
      expect(await end, HoldEnd.stopped);
    });

    test('the home page takes an open tutor as it is', () async {
      final open = i3.open('Tutor', kTutorClass);
      final end = hold(() => i3.open('Tutor', kTutorClass), adopt: true);
      await until(() => i3.full.contains(open.id));
      expect((starts, i3.windows.length), (0, 1));
      i3.close(open);
      await until(() => starts == 1 && i3.full.isNotEmpty);
      stop.complete();
      expect(await end, HoldEnd.stopped);
    });

    test('the home page without an open tutor starts one', () async {
      final end = hold(() => i3.open('Tutor', kTutorClass), adopt: true);
      await until(() => i3.full.isNotEmpty);
      expect(starts, 1);
      stop.complete();
      expect(await end, HoldEnd.stopped);
    });

    test('the new window can be the one that was held first', () async {
      final open = i3.open('Tutor', kTutorClass);
      Desktop? short;
      final end = hold(() {
        final added = short = i3.open('Tutor', kTutorClass);
        // i3 lists the new one first when its workspace comes first.
        i3.windows
          ..remove(added)
          ..insert(0, added);
      });
      await until(() => i3.full.contains(short?.id));
      i3.close(short!);
      await until(() => i3.full.contains(open.id));
      expect(starts, 1);
      stop.complete();
      expect(await end, HoldEnd.stopped);
    });
  });
}
