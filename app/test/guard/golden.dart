import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:test/test.dart';

/// The key `scripts/dart_parity.py` signs with.
final goldenKey = HmacKey(utf8.encode('secret'));

/// The moment its entries are written.
final goldenNow = DateTime.utc(2026, 12, 24, 11, 30, 1, 0, 250);

/// What Python answered (`scripts/dart_parity.py`): one file, or a folder of
/// numbered ones.
List<dynamic> golden(String name) {
  final path = 'test/guard/golden/$name';
  final folder = Directory(path);
  final files = folder.existsSync()
      ? (folder.listSync().map((file) => file.path).toList()..sort())
      : ['$path.json'];
  return [
    for (final file in files)
      ...jsonDecode(File(file).readAsStringSync()) as List<dynamic>,
  ];
}

/// The guard's log lines of the running test.
List<String> catchLog() {
  final lines = <String>[];
  final before = guardLog;
  guardLog = lines.add;
  addTearDown(() => guardLog = before);
  return lines;
}
