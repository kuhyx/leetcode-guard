import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/evening.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/lock_extras.dart';
import 'package:leetcode_guard/guard/lock_kinds.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/lock_session.dart';
import 'package:leetcode_guard/guard/netcheck.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'lock_rig.dart';

const three = Duration(seconds: 3);

void main() {
  test('every kind of run gets its lock', () {
    catchLog();
    for (final (kind, preview, type) in [
      (RunKind.demo, false, LockSession),
      (RunKind.production, false, LockSession),
      (RunKind.evening, false, EveningSession),
      (RunKind.evening, true, TomorrowSession),
    ]) {
      final session = Rig(kind: kind, preview: preview).session;
      expect(session.runtimeType, type);
      expect(session.run.demo, kind == RunKind.demo);
      expect(session.remembersStudy, type == LockSession);
    }
  });

  test('ending the evening exits 10 and writes nothing', () async {
    catchLog();
    final rig = Rig(kind: RunKind.evening);
    await rig.arm();
    await rig.poll(['old']);
    final text = rig.text;
    rig.session.openEscape();
    expect(rig.window.form, isNull);
    expect(rig.session.model.showEscape, isFalse);
    await (rig.session as EveningSession).endEvening();
    await (rig.session as EveningSession).endEvening();
    await settle();
    expect(rig.code, exitEndEvening);
    expect(rig.window.events.where((e) => e == 'close'), hasLength(1));
    await rig.wait(const Duration(minutes: 1));
    expect(rig.text, text);
    expect(rig.charges, isEmpty);
  });

  /// An evening lock that LeetCode's own outage has just reached.
  Future<Rig> inOutage({DateTime? at}) async {
    final rig = Rig(kind: RunKind.evening, at: at)
      ..verdict = NetworkVerdict.remoteOutage;
    await rig.arm();
    await rig.poll(['old']);
    while (rig.session.ways.outage.diagnosis == null) {
      await rig.poll(null);
    }
    return rig;
  }

  test('solves after an outage pay the evening', () async {
    catchLog();
    final rig = await inOutage();
    expect(rig.charges, isEmpty);
    expect(rig.session.released, isFalse);
    await rig.poll(['old']);
    expect(rig.session.model.unlocked, isFalse);
    expect(rig.session.ways.outage.note, isNull);
    await rig.poll(['one', 'old']);
    expect(rig.charges, ['leetcode']);
    expect(rig.session.released, isTrue);
    await rig.wait(three);
    expect(rig.code, 0);
    expect(rig.charges, ['leetcode']);
  });

  test('an evening that ends unpaid is charged to its outage', () async {
    catchLog();
    final rig = await inOutage();
    await rig.poll(['old']);
    await (rig.session as EveningSession).endEvening();
    await (rig.session as EveningSession).endEvening();
    await settle();
    expect(rig.code, exitEndEvening);
    expect(rig.charges, [Source.outage]);
  });

  test('an outage is never charged to the day after', () async {
    catchLog();
    final rig = await inOutage(at: DateTime(2026, 8, 10, 23, 50));
    rig.waited += const Duration(minutes: 20);
    await rig.session.close();
    expect(rig.charges, isEmpty);
  });

  test('an outage that cannot be charged still lets go', () async {
    catchLog();
    final rig = await inOutage();
    File(rig.home.ledger).deleteSync();
    Directory(rig.home.ledger).createSync();
    await rig.session.close();
    await settle();
    expect(rig.code, 0);
  });

  test("another process's charge ends the evening lock", () async {
    catchLog();
    final rig = Rig(kind: RunKind.evening);
    await rig.arm();
    await rig.poll(['old']);
    // The same day's lock elsewhere pays the rung.
    final other = Rig(home: rig.home);
    await other.arm();
    await other.poll(['one', 'old']);
    await other.poll(['two', 'one', 'old']);
    final text = rig.text;
    expect(rig.charges, ['leetcode']);
    await rig.later.pass(three);
    await settle();
    expect(rig.session.released, isTrue);
    await rig.wait(three);
    expect(rig.code, 0);
    expect(rig.text, text);
    await other.session.close();
  });

  test('a credit check that throws is tried again', () async {
    final log = catchLog();
    var looks = 0;
    var paid = false;
    final rig = Rig(
      kind: RunKind.evening,
      paid: () {
        looks++;
        if (looks == 1 || looks == 3) throw StateError('disk');
        return paid;
      },
    );
    await rig.arm();
    await rig.later.pass(three);
    await rig.later.pass(three);
    await rig.later.pass(three);
    expect(rig.session.released, isFalse);
    expect(log.join('\n'), contains('evening: the credit check failed'));
    await rig.session.release(rig.session.lastProbe);
    expect(rig.session.released, isFalse);
    expect(log.join('\n'), contains('evening: stand-down held'));
    paid = true;
    // The ledger did not change: a held release still looks again.
    put(rig.home.ledger, '{"version": 1, "entries": []}');
    await rig.later.pass(three);
    expect(rig.session.released, isTrue);
    await rig.wait(three);
    expect(rig.code, 0);
  });

  test('a charge gone again before the release is looked for again', () async {
    catchLog();
    final answers = [true, false];
    final rig = Rig(
      kind: RunKind.evening,
      paid: () => answers.isEmpty || answers.removeAt(0),
    );
    await rig.arm();
    await rig.later.pass(three);
    expect(rig.session.released, isFalse);
    await rig.later.pass(three);
    expect(rig.session.released, isTrue);
    await rig.wait(three);
    expect(rig.code, 0);
    expect(rig.charges, isEmpty);
  });

  test('a paid check that throws holds the release', () async {
    catchLog();
    final rig = Rig(
      kind: RunKind.evening,
      paid: () => throw StateError('disk'),
    );
    await rig.arm();
    await rig.session.release(rig.session.lastProbe);
    expect(rig.session.released, isFalse);
    await rig.session.close();
  });

  test('the morning session stands the lock down without a charge', () async {
    catchLog();
    final rig = Rig(
      at: DateTime(2026, 8, 10, 6),
      extras: LockExtras(morning: (_) async => 'the morning session runs'),
    );
    await rig.arm();
    await rig.poll(['old']);
    final text = rig.text;
    await rig.later.pass(const Duration(seconds: 15));
    await settle();
    expect(rig.session.released, isTrue);
    expect(rig.window.events, contains('warn ${Glyph.blind}'));
    await rig.wait(three);
    expect(rig.code, 0);
    expect(rig.text, text);
    expect(rig.charges, isEmpty);
  });

  test('the turn is taken first, and its failure locks anyway', () async {
    final log = catchLog();
    final rig = Rig(
      extras: LockExtras(
        takeTurn: ({required wait}) async => throw StateError('busy'),
      ),
      resumeStudy: true,
    );
    await rig.arm();
    expect(rig.window.events, contains('locked'));
    expect(rig.study.calls, contains('resume'));
    expect(log.join('\n'), contains('could not wait for the turn'));
    await rig.session.close();
  });

  test('a lock closed while it waits never takes the screen', () async {
    catchLog();
    final turn = Completer<void>();
    final rig = Rig(
      extras: LockExtras(takeTurn: ({required wait}) => turn.future),
    );
    await rig.arm();
    await rig.session.close();
    turn.complete();
    await settle();
    expect(rig.code, 0);
    expect(rig.window.events, ['close']);
  });

  for (final fails in [false, true]) {
    test('the ledger is synced once the window is gone ($fails)', () async {
      final log = catchLog();
      late Rig rig;
      final seen = <List<String>>[];
      rig = Rig(
        syncOnClose: true,
        extras: LockExtras(
          sync: () async {
            seen.add([...rig.window.events]);
            if (fails) throw StateError('no repo');
          },
        ),
      );
      await rig.arm();
      await rig.session.close();
      await settle();
      expect(seen.single.last, 'close');
      expect(rig.code, 0);
      expect(log.join('\n').contains('closed with a failure'), fails);
    });
  }

  test('what study mode asks of the lock', () async {
    catchLog();
    final rig = Rig();
    await rig.arm();
    await rig.poll(['old']);
    final session = rig.session
      ..say('no browser')
      ..say('open it yourself', url: 'http://x')
      ..onReveal(4)
      ..fallOpenReview()
      ..learnUnavailable('no tutor');
    expect(session.ledger.has('ac:old'), isTrue);
    expect(session.decision().state.locked, isTrue);
    expect(session.review, isNull);
    expect(session.verifying, isFalse);
    expect(session.bellDown, isFalse);
    expect(
      rig.window.events,
      containsAll(['warn ${Glyph.blind}', 'warn ${Glyph.blind} http://x']),
    );
    await session.close();
  });

  test('the default check of the charge reads the key file given', () async {
    catchLog();
    final rig = Rig(kind: RunKind.evening);
    await rig.arm();
    await rig.poll(['one', 'old']);
    await rig.poll(['two', 'one', 'old']);
    expect(rig.session.released, isTrue);
    File('${rig.home.home}/key').deleteSync();
    expect(rig.session.mayRelease(), isFalse);
    await rig.session.close();
  });
}
