import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

/// An empty home folder that is gone after the test.
GuardFiles tempHome() {
  final folder = Directory.systemTemp.createTempSync('guard');
  addTearDown(() => folder.deleteSync(recursive: true));
  return GuardFiles(folder.path);
}

/// Puts [json] in [path], or [json] itself when it is a text.
void put(String path, Object json) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(json is String ? json : jsonEncode(json));
