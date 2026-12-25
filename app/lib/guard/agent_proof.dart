/// Whether an agent release claim comes from a Claude agent's own test run
/// (`_agent_proof.py`).
///
/// Such a claim outranks every locker, so it counts only when it names a lock
/// that is up, runs under a Claude Code CLI as do all processes between them,
/// all started after that lock, and is young. Anything else is ignored and the
/// lock stays up.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_claims.dart';

/// The app name of a release claim.
const agentApp = 'agent_release';

/// How old a releasing process may be.
const maxRelease = Duration(minutes: 20);

@Native<Long Function(Int32)>(symbol: 'sysconf', isLeaf: true)
external int _sysconf(int name);

/// `_SC_CLK_TCK`.
const _clockTicks = 2;

/// One process as `/proc` shows it; `start` is in epoch seconds.
typedef _Proc = ({int pid, int parent, double start, String exe});

/// Checks release claims against the processes of this machine.
class AgentProof {
  /// Reads processes under [root]; [claudeDir] holds the CLI's executables.
  new({
    this.root = '/proc',
    String? claudeDir,
    int? ticks,
    this.now = DateTime.now,
  }) : claudeDir =
           claudeDir ??
           '${Platform.environment['HOME']}/.local/share/claude/versions',
       ticks = ticks ?? _sysconf(_clockTicks);

  /// The process folder.
  final String root;

  /// Where the Claude Code CLI's executables live.
  final String claudeDir;

  /// Clock ticks in a second.
  final int ticks;

  /// The clock.
  final DateTime Function() now;

  final _warned = <(String, String)>{};

  /// [claims] less every release that breaks a rule.
  List<Claim> honoured(List<Claim> claims) => [
    for (final claim in claims)
      if (claim.app != agentApp || _valid(claim, claims)) claim,
  ];

  bool _valid(Claim claim, List<Claim> claims) {
    final lock = claims
        .where(
          (c) =>
              c.instanceId == claim.released &&
              c.app != agentApp &&
              c.grab != 'none',
        )
        .firstOrNull;
    final why = lock == null
        ? 'it names no live lock'
        : _refusal(claim.pid, lock);
    if (why != null && _warned.add((claim.instanceId, why))) {
      guardLog('agent release ${claim.instanceId} ignored: $why');
    }
    return why == null;
  }

  /// Why process [pid] may not release [lock], or null.
  String? _refusal(int pid, Claim lock) {
    final chain = _chainBelowClaude(pid);
    if (chain == null || chain.isEmpty) {
      return 'pid $pid is not run by a Claude agent '
          '(no Claude Code CLI above it)';
    }
    final since = DateTime.tryParse(lock.started);
    if (since == null) return "${lock.app}'s claim has no readable start";
    final sinceSeconds = since.microsecondsSinceEpoch / 1e6;
    final early = chain.where((p) => p.start < sinceSeconds).lastOrNull;
    if (early != null) {
      return "pid ${early.pid} started before ${lock.app}'s lock came up "
          '(a release is never armed ahead of a lock)';
    }
    final age = now().microsecondsSinceEpoch / 1e6 - chain.first.start;
    if (age > maxRelease.inSeconds) {
      return 'pid $pid is over ${maxRelease.inMinutes} min old';
    }
    return null;
  }

  /// [pid] and its ancestors below the nearest Claude CLI. Null when there is
  /// none above it, or the walk breaks.
  List<_Proc>? _chainBelowClaude(int pid) {
    final boot = _bootTime();
    if (boot == null) return null;
    final chain = <_Proc>[];
    var next = pid;
    while (chain.length < 64 && next > 1) {
      final process = _read(next, boot);
      if (process == null) return null;
      final exe = process.exe;
      if (exe.isNotEmpty && File(exe).parent.path == claudeDir) return chain;
      chain.add(process);
      next = process.parent;
    }
    return null;
  }

  /// The epoch second the machine booted.
  double? _bootTime() {
    try {
      for (final line in File('$root/stat').readAsLinesSync()) {
        if (line.startsWith('btime ')) {
          return double.tryParse(line.split(RegExp(r'\s+'))[1]);
        }
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }

  _Proc? _read(int pid, double boot) {
    final String stat;
    try {
      final bytes = File('$root/$pid/stat').readAsBytesSync();
      stat = utf8.decode(bytes, allowMalformed: true);
    } on FileSystemException {
      return null;
    }
    // The name in brackets may hold spaces and brackets itself.
    final end = stat.lastIndexOf(')');
    if (end < 0) return null;
    final rest = stat.substring(end + 1).trim().split(RegExp(r'\s+'));
    if (rest.length < 20) return null;
    final parent = int.tryParse(rest[1]);
    final startTicks = int.tryParse(rest[19]);
    if (parent == null || startTicks == null) return null;
    var exe = '';
    try {
      exe = Link('$root/$pid/exe').targetSync();
    } on FileSystemException {
      // Another user's process: it has no readable executable.
    }
    return (
      pid: pid,
      parent: parent,
      start: boot + startTicks / ticks,
      exe: exe,
    );
  }
}
