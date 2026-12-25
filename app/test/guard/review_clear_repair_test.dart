import 'dart:io';

import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entries.dart';
import 'package:leetcode_guard/guard/review_clear_repair.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/tutor_files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

final Day _day = Day(2026, 11, 24);
final DateTime _now = DateTime.utc(2026, 11, 26, 12);
const _key = 'golden-key\n';

Ledger _charged({bool charge = true}) {
  final ledger = Ledger(keyReadable: true);
  if (charge) {
    final maker = EntryMaker(now: _now, key: HmacKey(_key.codeUnits));
    ledger.append([maker.charge(_day)]);
  }
  return ledger;
}

void main() {
  final rows = golden('review_clear_repair').cast<Json>();

  /// A home with the key and the tutor files of [row].
  GuardFiles homeOf(Json row) {
    final files = tempHome();
    put('${files.home}/key', _key);
    for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
      if (value != null) put('${files.tutor}/$key', value);
    }
    return files;
  }

  Curriculum curriculumOf(Json row) =>
      Curriculum.fromJson({'units': row['curriculum']});

  test('the repair answers and mints as Python does', () {
    catchLog();
    for (final (index, row) in rows.indexed) {
      final files = homeOf(row);
      final key = HmacKey(_key.codeUnits);
      final ledger = _charged(charge: row['charge']! as bool);
      final unit = row['unit']! as String;
      final answers = [
        for (var i = 0; i < 2; i++)
          repairReviewClear(
            ledger,
            day: _day,
            unit: unit,
            curriculum: curriculumOf(row),
            maker: EntryMaker(now: _now, key: key),
            tutor: TutorFiles(files.tutor, key),
          ).text,
      ];
      expect(answers, row['answers'], reason: 'case $index');
      final entry = ledger.entries['review-clear:${_day.key}:$unit'];
      expect(
        entry == null
            ? null
            : [entry.id, entry.day, entry.amount, entry.detail],
        row['entry'],
        reason: 'case $index',
      );
    }
  });

  test('a card one millisecond before the local midnight refuses', () {
    catchLog();
    final files = tempHome();
    final key = HmacKey(_key.codeUnits);
    final end = DateTime(2026, 11, 25).millisecondsSinceEpoch;
    Json signed(Json row) => {...row, 'hmac': key.sign(row)};
    final tutorFiles = rows.first['files']! as Json;
    put('${files.tutor}/ledger.json', tutorFiles['ledger.json']! as String);
    final unit = curriculumOf(rows.first).units.first;
    Repair run(num at, int card) {
      put('${files.tutor}/review_due.json', {
        'entries': [
          for (final module in ['a', 'b'])
            signed({
              'kind': 'review_due',
              'detail': {
                'subject': unit.subject,
                'module': module,
                'due_ms': [card],
                'at': at,
              },
            }),
        ],
      });
      return repairReviewClear(
        _charged(),
        day: _day,
        unit: 'a',
        curriculum: curriculumOf(rows.first),
        maker: EntryMaker(now: _now, key: key),
        tutor: TutorFiles(files.tutor, key),
      );
    }

    expect(run(end / 1000, end), Repair.minted);
    expect(run(end / 1000, end - 1), Repair.refused);
    expect(run(end / 1000 - 1, end), Repair.refused);
  });

  test('the command mints, saves, asks for a push and then says so', () async {
    final row = rows.first;
    final files = homeOf(row);
    _charged().save(files.ledger);
    final said = <String>[];
    final spawned = <List<String>>[];
    Future<int> run() => cmdRepairReviewClear(
      files: files,
      curriculum: curriculumOf(row),
      now: _now,
      say: said.add,
      keyPath: '${files.home}/key',
      unit: 'a',
      spawn: (command) async => spawned.add(command),
    );

    expect(await run(), 0);
    final written = File(files.ledger).readAsStringSync();
    expect(await run(), 0);
    expect(File(files.ledger).readAsStringSync(), written);
    expect(said, [
      'minted review-clear:2026-11-24:a',
      'already minted review-clear:2026-11-24:a',
    ]);
    expect(spawned, hasLength(1));
    final ledger = Ledger.load(files.ledger, HmacKey(_key.codeUnits));
    final entry = ledger.entries['review-clear:2026-11-24:a']!;
    expect(entry.verified, isTrue);
    expect(entry.createdAt, isoLocal(_now));
  });

  test('the command refuses without a curriculum and writes nothing', () async {
    catchLog();
    final files = tempHome();
    final said = <String>[];
    final code = await cmdRepairReviewClear(
      files: files,
      curriculum: null,
      now: _now,
      say: said.add,
      keyPath: '${files.home}/none',
    );
    expect(code, 1);
    expect(said, ['refused review-clear:2026-11-24:prefix-sums']);
    expect(File(files.ledger).existsSync(), isFalse);
  });
}
