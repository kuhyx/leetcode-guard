import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

LedgerEntry entry(String id, {String kind = Kind.credit, String? slug}) =>
    LedgerEntry(
      id: id,
      kind: kind,
      day: '2026-12-24',
      createdAt: '2026-12-24T10:00:00+01:00',
      amount: 1,
      detail: {'title_slug': ?slug},
    );

void main() {
  late Directory dir;
  late String path;
  final log = <String>[];
  final key = HmacKey(utf8.encode(' \nsecret\n'));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ledger');
    path = '${dir.path}/data/ledger.json';
    log.clear();
    guardLog = log.add;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('signs and writes what Python does (scripts/dart_parity.py)', () {
    final golden = jsonDecode(
      File('test/guard/golden/signed.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final row = golden['entry'] as Map<String, dynamic>;
    final read = LedgerEntry.fromJson(row)!;
    expect(read.sign(key).signature, row['hmac']);
    expect(read.check(key).verified, isTrue);
    expect(indentedJson(row), golden['indented']);
  });

  test('a saved ledger reads back, and an edit shows', () {
    final ledger = Ledger.load(path, key);
    expect(
      ledger.append([
        entry('ac:1', slug: 'two-sum').sign(key),
        entry('ac:1', slug: 'other').sign(key),
        entry('ac:2', kind: Kind.seen, slug: 'add').sign(key),
        entry('charge:2026-12-24', kind: Kind.charge).sign(key),
      ]),
      3,
    );
    expect(ledger.save(path), isTrue);
    expect(log, isEmpty);

    final file = File(path);
    file.writeAsStringSync(file.readAsStringSync().replaceFirst('add', 'bad'));
    final again = Ledger.load(path, key);
    expect(again.tampered, 1);
    expect(again.has('ac:2'), isTrue);
    expect(again.entries['ac:1']!.verified, isTrue);
    expect(again.solvedSlugs, {'two-sum', 'bad'});
    expect(again.ofKind(Kind.charge), hasLength(1));
    expect(log.single, contains('signature check'));
  });

  test('without a key nothing is called forged', () {
    expect(HmacKey.read('${dir.path}/none'), isNull);
    Ledger(keyReadable: false)
      ..append([entry('ac:1').sign(null)])
      ..save(path);
    final read = Ledger.load(path, null);
    expect((read.keyReadable, read.tampered), (false, 0));
    expect(read.entries['ac:1']!.signature, isNull);
  });

  test('an unusable file is an empty ledger, and says so', () {
    File(path).parent.createSync();
    for (final text in ['{', '[]', '{"entries": 3}']) {
      File(path).writeAsStringSync(text);
      expect(Ledger.load(path, key).entries, isEmpty);
      expect(log.removeLast(), contains('taken as empty'));
    }
    File(path).writeAsStringSync('{"entries": [7, {"entry_id": "x"}]}');
    expect(Ledger.load(path, key).unparsable, 2);
  });

  test('a failed write is told, not thrown', () {
    File('${dir.path}/data').writeAsStringSync('a file, no folder');
    expect(Ledger(keyReadable: true).save(path), isFalse);
    expect(log.single, contains('could not write'));
  });

  test('a time reads as in Python', () {
    expect(
      isoLocal(DateTime(2026, 1, 2, 3, 4, 5)),
      startsWith('2026-01-02T03:04:05'),
    );
    expect(
      isoLocal(DateTime(2026, 1, 2, 3, 4, 5, 6, 7)),
      contains('05.006007'),
    );
    expect(isoLocal(DateTime(2026)), matches(r'[+-]\d\d:\d\d$'));
  });

  test('a key of white space only is empty, and the real path is read', () {
    final file = File('${dir.path}/key')..writeAsStringSync(' \n');
    expect(HmacKey.read(file.path)!.sign({}), HmacKey(const []).sign({}));
  });
}
