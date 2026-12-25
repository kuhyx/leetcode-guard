/// `leetcode-guard-web`: the status API (`_web_server.py`).
///
/// Only wiring: everything lives in `lib/guard/web_server.dart`. The one
/// argument is the path of `curriculum.json`.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/web_server.dart';

Future<void> main(List<String> args) async {
  if (args case [final curriculum]) {
    exit(await serveWeb(GuardFiles.real(), curriculum: curriculum));
  }
  stderr.writeln('usage: leetcode_guard_web <path of curriculum.json>');
  exit(64);
}
