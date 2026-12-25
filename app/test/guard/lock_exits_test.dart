import 'dart:async';

import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'lock_rig.dart';

typedef Json = Map<String, dynamic>;

/// A lock that has been armed and has heard of one old solve.
Future<Rig> locked({bool syncOnClose = false}) async {
  final rig = Rig(syncOnClose: syncOnClose);
  await rig.arm();
  await rig.poll(['old']);
  return rig;
}

/// Six checks without an answer: three minutes blind.
Future<void> blind(Rig rig) async {
  for (var i = 0; i < 6; i++) {
    await rig.poll(null);
  }
}

/// Solves what the day asks, so the lock releases.
Future<void> solve(Rig rig) async {
  await rig.poll(['one', 'old']);
  await rig.poll(['two', 'one', 'old']);
}

/// The ledger stays [text] however long the lock is left and asked.
Future<void> quiet(Rig rig, String text) async {
  if (!rig.session.run.closed) await rig.poll(['three', 'two', 'one', 'old']);
  await rig.wait(const Duration(minutes: 1));
  expect(rig.text, text);
}

/// Where a file of the theory golden goes.
String pathOf(Rig rig, String name) => switch (name) {
  'guard_ledger' => rig.home.ledger,
  'pool_cache' => rig.home.pool,
  'theory_phase' => rig.home.phase,
  'unit_finish' => rig.home.unitFinish,
  _ => '${rig.home.tutor}/$name.json',
};

void main() {
  test('theory with the tutor unlocks, with one charge', () async {
    catchLog();
    final parts = golden('theory').cast<Json>();
    final look = {...parts[20], ...parts[21]};
    final files = look['files'] as Json;
    final home = tempHome();
    final curriculum = '${home.home}/curriculum.json';
    final rig = Rig(
      home: home,
      at: DateTime.fromMicrosecondsSinceEpoch(look['now'] as int),
      curriculum: curriculum,
    );
    put(curriculum, files['curriculum'] as String);
    await rig.arm();
    // Written after the lock is up, as the tutor writes them.
    for (final MapEntry(:key, :value) in files.entries) {
      if (key != 'curriculum' && key != 'guard_ledger') {
        put(pathOf(rig, key), value as String);
      }
    }
    expect(rig.session.released, isFalse);
    await rig.poll([]);
    expect(rig.session.released, isTrue);
    expect(rig.charges, ['leetcode']);
    final text = rig.text;
    expect(text, contains('tutor-theory'));
    await quiet(rig, text);
    expect(rig.code, 0);
    expect(rig.window.events.where((e) => e == 'close'), hasLength(1));
  });

  test('a spent escape budget shows no way out, an outage still has', () async {
    catchLog();
    final rig = Rig();
    final tracker = rig.session.ways.kit.ordinary;
    while (!tracker.exhausted(today: utcDay(rig.now()))) {
      tracker.record((
        reason: 'r',
        onset: 'now',
        severity: 1,
        description: 'd' * 200,
      ), today: utcDay(rig.now()));
    }
    await rig.arm();
    await rig.poll(['old']);
    expect(rig.session.model.showEscape, isFalse);
    await blind(rig);
    expect(rig.session.model.showEscape, isFalse);
    expect(rig.session.released, isFalse);
    expect(rig.charges, isEmpty);
    // The account of an outage has its own budget.
    await rig.poll(['old']);
    rig.verdict = NetworkVerdict.localOffline;
    await blind(rig);
    await rig.wait(const Duration(minutes: 5));
    await rig.poll(null);
    expect(rig.session.model.showEscape, isTrue);
    rig.session.openEscape();
    rig.session.openEscape();
    expect(rig.window.events.where((e) => e.startsWith('form')), [
      'form network-incident',
    ]);
    rig.window.grant();
    await settle();
    expect(rig.charges, ['network-incident']);
    await quiet(rig, rig.text);
    expect(rig.code, 0);
  });

  test('a form accepted after the solve charges nothing more', () async {
    catchLog();
    final rig = await locked();
    rig.session.openEscape();
    await solve(rig);
    final text = rig.text;
    rig.window.grant();
    await settle();
    expect(rig.text, text);
    expect(rig.charges, ['leetcode']);
    await quiet(rig, text);
  });

  test('closing from outside writes nothing, once', () async {
    catchLog();
    final rig = await locked();
    final text = rig.text;
    await rig.session.close();
    await rig.session.close();
    await settle();
    expect(rig.code, 0);
    expect(rig.study.calls.where((c) => c == 'windDown'), hasLength(1));
    expect(rig.window.events.where((e) => e == 'close'), hasLength(1));
    await quiet(rig, text);
    expect(rig.charges, isEmpty);
    // Nor does a late release.
    await rig.session.release(rig.session.lastProbe);
    expect(rig.session.released, isFalse);
  });

  test('a check in flight at the close writes nothing', () async {
    catchLog();
    final rig = await locked();
    final text = rig.text;
    await rig.later.pass(rig.session.run.interval);
    await rig.session.close();
    await rig.poll(['two', 'one', 'old']);
    expect(rig.text, text);
  });

  test('a hung study does not keep the lock up', () async {
    final log = catchLog();
    final rig = await locked();
    rig.study.body = () => Completer<void>().future;
    await solve(rig);
    expect(rig.session.released, isTrue);
    expect(rig.session.model.unlocked, isFalse);
    await rig.wait(const Duration(seconds: 5));
    expect(rig.session.model.unlocked, isTrue);
    await rig.wait(const Duration(seconds: 3));
    expect(rig.session.run.closed, isTrue);
    await rig.wait(const Duration(seconds: 5));
    expect(rig.code, 0);
    expect(rig.charges, ['leetcode']);
    expect(log, contains('ending study mode takes too long; going on'));
  });

  test('a study that throws is passed over', () async {
    final log = catchLog();
    final rig = await locked();
    rig.study.body = () async => throw StateError('study');
    await solve(rig);
    await rig.wait(const Duration(seconds: 3));
    expect(rig.code, 0);
    expect(rig.charges, ['leetcode']);
    expect(log.join('\n'), contains('putting the lock back failed'));
  });

  for (final warnBreaks in [false, true]) {
    test('a window that cannot paint still closes ($warnBreaks)', () async {
      final log = catchLog();
      final rig = await locked();
      rig.window
        ..brokenPaint = true
        ..brokenWarn = warnBreaks;
      // A locked repaint that fails leaves the lock up and polling.
      await rig.poll(['old']);
      expect(rig.session.released, isFalse);
      expect(rig.session.run.closed, isFalse);
      expect(log.join('\n'), contains('an error inside the lock'));
      expect(log.join('\n'), contains('_onPoll'));
      expect(
        log.join('\n').contains('and the window could not say so'),
        warnBreaks,
      );
      expect(rig.charges, isEmpty);
      // The next check still pays the day.
      await rig.poll(['one', 'old']);
      expect(rig.session.released, isTrue);
      await rig.wait(const Duration(seconds: 3));
      expect(rig.code, 0);
      expect(rig.charges, ['leetcode']);
      expect(
        rig.window.events.contains('warn ${Glyph.blind}'),
        isNot(warnBreaks),
      );
      await quiet(rig, rig.text);
    });
  }

  test('a failed extra check is not blind time', () async {
    catchLog();
    final rig = await locked();
    rig.session.poller.poke();
    await rig.poll(null);
    expect(rig.session.poller.state.consecutiveUnverifiable, 0);
  });
}
