import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/difficulty.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/gate_today.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/off_days.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/submission.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

const tick = '2026-08-01T10:00:00.000Z-0000-pc';
final tuesday = Day(2026, 8, 11);

/// A shared list with these days in this [state].
Map<String, Object> list(String state, List<Day> days) => {
  for (final day in days)
    day.key: {
      'id': day.key,
      'fields': {
        'state': [state, tick],
      },
      'deleted': false,
    },
};

/// A project that takes the gate's place on [day].
Map<String, Object> project(Day day) => {
  'projects': [
    {
      'id': 'game',
      'name': 'Game',
      'start': day.key,
      'end': day.key,
      'replaces': ['leetcode'],
      'daily_minutes': 60,
      'unlock_minutes': 30,
    },
  ],
};

void main() {
  late GuardFiles files;
  setUp(() {
    files = tempHome();
    catchLog();
  });

  GateDecision ask({Ledger? ledger, bool demo = false}) => decideToday(
    ledger ?? Ledger(keyReadable: true),
    day: tuesday,
    now: goldenNow,
    key: goldenKey,
    files: files,
    demo: demo,
  );

  void penalty(Map<String, Object> note, {HmacKey? key}) => put(
    files.workdayPenalty,
    {...note, if (key != null) 'hmac': key.sign(note)},
  );

  group('decideToday', () {
    test('a day like any other is locked, and past ones are owed', () {
      expect(ask().state, GateState.insufficient);
      expect(ask().debt.missedDays, 7);
      expect(ask(demo: true).debt.missedDays, 0);
    });

    test('a free day costs nothing, and a past one is not owed', () {
      put(files.freeDays, list('free', [tuesday, tuesday.plus(-1)]));
      expect(ask().state, GateState.freeDay);
      expect(ask().debt.missedDays, 6);
    });

    test('neither is a sick day or one of a focus project', () {
      put(files.sickDays, list('sick', [tuesday.plus(-1)]));
      put(files.focusProjects, project(tuesday));
      expect(ask().state, GateState.focusDay);
      expect(ask().reason, contains('Game'));
      expect(ask().debt.missedDays, 6);
    });

    test('a day both sick and of a project is told as sick', () {
      put(files.sickDays, list('sick', [tuesday]));
      put(files.focusProjects, project(tuesday));
      expect(ask().state, GateState.sickDay);
    });

    test('the signed difficulty prices a solve', () {
      final maker = EntryMaker(now: goldenNow, key: goldenKey);
      const solve = AcSubmission(
        id: '1',
        title: 'N Queens',
        slug: 'n-queens',
        timestamp: 1786400000,
        lang: 'dart',
      );
      Ledger(keyReadable: true)
        ..append([
          difficultyRow('n-queens', 'Hard', now: goldenNow, key: goldenKey),
        ])
        ..save(files.difficulty);
      final ledger = Ledger(keyReadable: true)
        ..append([maker.credit(solve, tuesday)]);
      expect(ask(ledger: ledger).balance.credits, 4);
    });
  });

  group('workdayPenalty', () {
    final note = {
      'penalty_date': tuesday.key,
      'issued_date': tuesday.plus(-1).key,
    };
    bool struck({HmacKey? key}) => workdayPenalty(
      tuesday,
      files: files,
      key: key ?? goldenKey,
      off: OffDays.read(files),
    );

    test('takes the discount of the day it names', () {
      expect(struck(), isFalse);
      penalty(note, key: goldenKey);
      expect(struck(), isTrue);
      final dearer = ask().needed;
      penalty({...note, 'penalty_date': '2026-08-12'}, key: goldenKey);
      expect(struck(), isFalse);
      expect(ask().needed, lessThan(dearer));
    });

    test('counts only when wake-alarm signed it', () {
      penalty(note);
      expect(struck(), isFalse);
      penalty(note, key: HmacKey([1]));
      expect(struck(), isFalse);
    });

    test('is void when the alarm was off that day', () {
      put(files.sickDays, list('sick', [tuesday.plus(-1)]));
      penalty(note, key: goldenKey);
      expect(struck(), isFalse);
      penalty({...note, 'issued_date': 'Monday'}, key: goldenKey);
      expect(struck(), isTrue);
    });
  });
}
