/// `leetcode_guard`: the command line, and the programs Python had
/// as modules of their own: `harvest`, `mcp`, `open` and `status-cli`.
///
/// Only wiring: the rules live in `lib/guard`. A run that may want a window
/// ends with `exitWantsWindow`; `scripts/leetcode_guard_run.sh` then goes on
/// as the lock's own program.
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/before_window.dart';
import 'package:leetcode_guard/guard/cli_args.dart';
import 'package:leetcode_guard/guard/cli_commands.dart';
import 'package:leetcode_guard/guard/coach_real.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/curriculum.dart';
import 'package:leetcode_guard/guard/difficulty_backfill.dart';
import 'package:leetcode_guard/guard/display_lines.dart';
import 'package:leetcode_guard/guard/error_report.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/flagged_cli.dart';
import 'package:leetcode_guard/guard/harvest_run.dart';
import 'package:leetcode_guard/guard/lock_run.dart';
import 'package:leetcode_guard/guard/mcp_server.dart';
import 'package:leetcode_guard/guard/open_cli.dart';
import 'package:leetcode_guard/guard/pool_resolve.dart';
import 'package:leetcode_guard/guard/postmortem_cli.dart';
import 'package:leetcode_guard/guard/program_end.dart';
import 'package:leetcode_guard/guard/review_clear_repair.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/shipped.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/snapshot_push.dart';
import 'package:leetcode_guard/guard/status_cli.dart';
import 'package:leetcode_guard/guard/sync.dart';

void main(List<String> argv) {
  final errors = installErrors();
  final run = runZonedGuarded(() async {
    var code = 1;
    try {
      code = await _run(argv);
    } on CliExit catch (end) {
      stdout.write(end.out);
      stderr.write(end.err);
      code = end.code;
    } on Object catch (error, stack) {
      errors.uncaught(error, stack);
    }
    await endProgram(code, failed: errors.uncaught);
  }, errors.uncaught);
  unawaited(run);
}

final GuardFiles _files = GuardFiles.real();
final Shipped _shipped = Shipped.around(Platform.resolvedExecutable);
final OrderPaths _paths = _shipped.paths(_files);
final Coach _coach = realCoach(_shipped.clusters, DateTime.now);
final http.Client _network = http.Client();

void _say(String line) => stdout.writeln(line);

Future<int> _run(List<String> argv) async => switch (argv) {
  ['harvest'] => await _harvest(),
  ['mcp'] => await serveMcp(
    _files,
    paths: _paths,
    key: HmacKey.read,
    clock: DateTime.now,
    input: stdin,
    out: _say,
  ),
  ['open'] => await openCli(
    files: _files,
    paths: _paths,
    key: HmacKey.read(),
    now: DateTime.now(),
  ),
  ['status-cli', ...final rest] => await statusCli(
    rest,
    files: _files,
    paths: _paths,
    key: HmacKey.read(),
    now: DateTime.now(),
    out: _say,
  ),
  _ => await _command(parseCliArgs(argv)),
};

Future<int> _harvest() {
  final key = HmacKey.read();
  return harvestMain(
    harvest: () =>
        runHarvest(_files, paths: _paths, key: key, clock: DateTime.now),
    lines: displayLines(
      _files,
      paths: _paths,
      key: key,
      coach: _coach,
      network: _network,
      clock: DateTime.now,
    ),
    out: _say,
  );
}

Future<int> _command(CliArgs args) async {
  final key = HmacKey.read();
  final now = DateTime.now();
  final common = Commands(
    files: _files,
    paths: _paths,
    key: key,
    now: now,
    out: _say,
  );
  final mirror = LedgerSync(_files, _network);
  final parts = RunParts(
    files: _files,
    paths: _paths,
    key: key,
    ask: () => openLeetCode(_files),
    waitForX: (timeout) => waitForXServer(
      timeout,
      probe: _xAnswers,
      display: Platform.environment['DISPLAY'],
    ),
    sync: (path) => mirror.syncQuietly(path, key),
    wasStudying: (_) => false,
    showLock: (_, _) async => exitWantsWindow,
    display: Platform.environment['DISPLAY'],
  );
  Curriculum? curriculum() => Curriculum.load(_shipped.curriculum);
  final chosen = chosenCommand(args, (
    probe: common.probe,
    status: common.status,
    check: common.check,
    login: common.login,
    sync: () => common.sync(() => mirror.syncQuietly(_files.ledger, key)),
    cacheStatements: common.cacheStatements,
    backfillDifficulty: ({required maxFetch}) => cmdBackfillDifficulty(
      files: _files,
      now: now,
      maxFetch: maxFetch,
      say: _say,
    ),
    pushSnapshot: () => cmdPushSnapshot(
      _files,
      gather: () => gatherSnapshot(
        _files,
        paths: _paths,
        key: key,
        coach: _coach,
        now: now,
        open: () => openLeetCode(_files),
      ),
      connect: () => openSnapshotStore(_files, _network),
      out: _say,
    ),
    flagged: ({required asJson}) =>
        flaggedCommand(_files, asJson: asJson, key: key),
    repairReviewClear: () => cmdRepairReviewClear(
      files: _files,
      curriculum: curriculum(),
      now: now,
      say: _say,
    ),
    tomorrow: () => tomorrowBeforeWindow(parts),
    postmortemDryRun: (unit) => cmdPostmortemDryRun(
      unit,
      files: _files,
      curriculum: curriculum(),
      now: now,
      say: _say,
    ),
  ));
  if (chosen != null) return await chosen();
  return await lockBeforeWindow(parts, switch (args) {
    _ when args.has('--evening') => .evening,
    _ when args.has('--production') => .production,
    _ => .demo,
  });
}

/// Whether the X server of `DISPLAY` takes a connection from this process.
bool _xAnswers() {
  final x11 = DynamicLibrary.open('libX11.so.6');
  final open = x11
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('XOpenDisplay');
  final close = x11
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('XCloseDisplay');
  final display = open(nullptr);
  if (display == nullptr) return false;
  close(display);
  return true;
}
