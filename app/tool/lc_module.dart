/// Builds tutor modules for LeetCode tasks that the unit's module did not
/// teach (kuhy, 2026-12-20: "make it into an action I can repeat").
///
///     dart tool/lc_module.dart add --unit stack-queue --after stack-queue \
///       --module <id> <title> <summary> <url> [<url>...] [--module ...]
///     dart tool/lc_module.dart rearm <subject> <id>...   (the detached half)
///
/// The /lc-module skill writes each title and summary and picks the pages;
/// `add` does the rest:
///
/// 1. it backs up the tutor subject, inserts the modules after `--after` (they
///    require it, at the same depth) and pins each to its pages;
/// 2. it maps them in the unit's `tutor.modules` (`curriculum.json`), so the
///    unit is back in THEORY until the tutor marks them done;
/// 3. it stops the lock (timer and service) while the tutor drafts the cards;
/// 4. it starts `rearm` detached, which starts the lock again the moment every
///    new module has cards (kuhy: "lock it once it is done, not earlier or
///    later"). A module that failed, or that the tutor did not begin within
///    [idleLimit], gets no cards: the lock comes back then too, so a
///    suspension never outlives its reason.
library;

import 'dart:convert';
import 'dart:io';

const _usage =
    'usage: lc_module.dart add --unit UNIT --after MODULE '
    '--module ID TITLE SUMMARY URL [URL...] [--module ...]\n'
    '       lc_module.dart rearm SUBJECT ID...';
const _units = ['leetcode-guard.timer', 'leetcode-guard.service'];
const _maxTitle = 80;
const _maxSummary = 300;

/// How long a module may stay untouched before the lock comes back.
const idleLimit = Duration(minutes: 15);

// Runs in the tutor's venv: its plan store and lock, never a hand-edited file.
const _insert = '''
import json, sys
from tutor.curriculum.context import Context
from tutor.curriculum.records import Module
from tutor.curriculum.subject_store import LOCK, Change
from tutor.store import data_dir
subject, after, mods = json.loads(sys.argv[1])
ctx = Context(data_dir())
with LOCK:
    meta, plan = ctx.subjects.need_meta(subject), ctx.subjects.plan(subject)
    ids = [m.id for m in plan.modules]
    clash = [m["id"] for m in mods if m["id"] in ids]
    if clash:
        sys.exit(f"already in the plan: {clash}")
    base = plan.module(after)
    if base is None:
        sys.exit(f"no module {after!r} in {subject}")
    at = ids.index(after) + 1
    for i, m in enumerate(mods):
        plan.modules.insert(at + i, Module(id=m["id"], title=m["title"],
            summary=m["summary"], requires=[after], depth=base.depth))
    plan.history.append({"rev": plan.rev, "at": ctx.clock(),
        "comment": "lc_module: " + ", ".join(m["id"] for m in mods)
        + f" after {after}"})
    if meta.status in {"completed", "review_only"}:
        meta.status = "active"
    ctx.subjects.commit(subject, meta, Change(plan=plan))
print("inserted", [m["id"] for m in mods])
if base.status != "mastered":  # rules.unlocked: every requires is mastered
    print(f"note: {after} is {base.status}, not mastered: they draft only "
          "once it is (the re-arm returns the lock after its idle limit)")
''';

/// One module to add.
typedef NewModule = ({
  String id,
  String title,
  String summary,
  List<String> urls,
});

/// What `add` was asked for.
typedef Request = ({String unit, String after, List<NewModule> modules});

/// A reason to stop, in words for the terminal.
final class Refused implements Exception {
  /// Stops with [message].
  const new(this.message);

  /// The reason.
  final String message;

  @override
  String toString() => message;
}

/// Reads the arguments after `add`.
Request parseAdd(List<String> args) {
  final found = <String, String>{};
  final modules = <NewModule>[];
  for (var i = 0; i < args.length;) {
    final name = args[i++];
    final start = i;
    while (i < args.length && !args[i].startsWith('--')) {
      i++;
    }
    final values = args.sublist(start, i);
    switch ((name, values)) {
      case ('--unit' || '--after', [final value]):
        found[name] = value;
      case ('--module', [final id, final title, final summary, ...final urls])
          when urls.isNotEmpty:
        modules.add((id: id, title: title, summary: summary, urls: urls));
      default:
        throw Refused('$name: wrong values\n$_usage');
    }
  }
  if (found case {'--unit': final unit, '--after': final after}
      when modules.isNotEmpty) {
    return (unit: unit, after: after, modules: modules);
  }
  throw const Refused(_usage);
}

/// Refuses what the tutor would: a long title or summary, a page with no https.
void checkModules(List<NewModule> modules) {
  for (final (:id, :title, :summary, :urls) in modules) {
    if (title.runes.length > _maxTitle || summary.runes.length > _maxSummary) {
      throw Refused('$id: title <= $_maxTitle, summary <= $_maxSummary chars');
    }
    if (urls.isEmpty || !urls.every((url) => url.startsWith('https://'))) {
      throw Refused('$id: give at least one https:// page');
    }
  }
}

Map<String, dynamic> _read(File file) =>
    jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> _tutorOf(Map<String, dynamic> doc, String unit) {
  for (final row in doc['units'] as List<dynamic>) {
    if (row case {'id': final Object id, 'tutor': final Map<String, dynamic> t}
        when id == unit) {
      return t;
    }
  }
  throw Refused('no unit "$unit" with a tutor subject');
}

/// The tutor subject of [unit] in the curriculum [file].
String subjectOf(File file, String unit) =>
    _tutorOf(_read(file), unit)['subject'] as String;

/// Adds [ids] to the tutor modules of [unit] in the curriculum [file], once.
void mapUnit(File file, String unit, List<String> ids) {
  final doc = _read(file);
  final have = _tutorOf(doc, unit)['modules'] as List<dynamic>;
  have.addAll([
    for (final id in ids)
      if (!have.contains(id)) id,
  ]);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(doc)}\n',
  );
}

/// Merges the pages of each module into the `pinned.json` [file].
void pin(File file, List<NewModule> modules) {
  final pins = file.existsSync() ? _read(file) : <String, dynamic>{};
  for (final module in modules) {
    pins[module.id] = module.urls;
  }
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent(' ').convert(pins)}\n',
  );
}

/// What a look at the plan says.
enum Verdict {
  /// A module still gets its cards.
  wait,

  /// Every module has cards.
  ready,

  /// Some module never will.
  stuck,
}

List<({String id, String status, int cards})> _rows(
  Map<String, dynamic> plan,
  List<String> ids,
) => [
  for (final row in plan['modules'] as List<dynamic>)
    if (row case {'id': final String id, 'status': final String status}
        when ids.contains(id))
      (id: id, status: status, cards: (row['cards'] ?? 0) as int),
];

/// Whether the lock may come back: [idle] is the time since the start.
Verdict verdict(Map<String, dynamic> plan, List<String> ids, Duration idle) {
  final rows = _rows(plan, ids);
  if (rows.length < ids.toSet().length) return Verdict.stuck;
  final done = rows.every(
    (row) =>
        (row.status == 'ready' || row.status == 'mastered') && row.cards > 0,
  );
  if (done) return Verdict.ready;
  if (rows.any((row) => row.status == 'generating')) return Verdict.wait;
  final failed = rows.any((row) => row.status == 'failed');
  return failed || idle >= idleLimit ? Verdict.stuck : Verdict.wait;
}

/// The action on one PC: where its files are, and its `systemctl`.
final class LcModule {
  /// The tutor and the guard of [home], the curriculum of the checkout [repo].
  const new({
    required this.home,
    required this.repo,
    this.systemctl = '/usr/bin/systemctl',
    this.poll = const Duration(seconds: 10),
    this.say = _print,
  });

  /// The home folder.
  final String home;

  /// The checkout whose `curriculum.json` gets the modules.
  final String repo;

  /// The program that stops and starts the lock.
  final String systemctl;

  /// The time between two looks at the plan.
  final Duration poll;

  /// Takes one line of the log.
  final void Function(String line) say;

  static void _print(String line) => stdout.writeln(line);

  void _tell(String text) =>
      say('${DateTime.now().toIso8601String().split('.').first} $text');

  String get _data => '$home/.local/share/tutor';

  Future<ProcessResult> _ctl(List<String> args) =>
      Process.run(systemctl, ['--user', ...args]);

  /// Inserts, pins and maps the modules, stops the lock, and gives [start] the
  /// arguments of `rearm` and the file for its words.
  Future<void> add(
    Request request,
    Future<void> Function(List<String> args, String log) start,
  ) async {
    final (:unit, :after, :modules) = request;
    checkModules(modules);
    final ids = [for (final module in modules) module.id];
    final curriculum = File('$repo/leetcode_guard/curriculum.json');
    final subject = subjectOf(curriculum, unit);
    final stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(RegExp('[-:]'), '')
        .replaceFirst('T', '-');
    final folder = '$_data/subjects/$subject';
    final backup = Directory('$_data/backups/lc-module-$stamp')
      ..createSync(recursive: true);
    for (final name in ['plan.json', 'meta.json', 'pinned.json']) {
      final file = File('$folder/$name');
      if (file.existsSync()) file.copySync('${backup.path}/$name');
    }
    final inserted = await Process.run('$home/src/tutor/.venv/bin/python', [
      '-c',
      _insert,
      jsonEncode([
        subject,
        after,
        [
          for (final m in modules)
            {'id': m.id, 'title': m.title, 'summary': m.summary},
        ],
      ]),
    ]);
    if (inserted.exitCode != 0) {
      throw Refused('the tutor did not take them: ${inserted.stderr}'.trim());
    }
    '${inserted.stdout}'.trim().split('\n').forEach(say);
    pin(File('$folder/pinned.json'), modules);
    mapUnit(curriculum, unit, ids);
    final log = '$home/.local/state/leetcode-guard/lc-module-$stamp.log';
    final stopped = await _ctl(['stop', ..._units]);
    if (stopped.exitCode != 0) {
      throw Refused('the lock did not stop: ${stopped.stderr}'.trim());
    }
    await start(['rearm', subject, ...ids], log);
    _tell(
      'mapped $ids in $unit; lock stopped; backup ${backup.path}; log $log',
    );
  }

  /// Starts the lock once [ids] have cards, or never will. Gives whether all
  /// have them and the lock is on again.
  Future<bool> rearm(String subject, List<String> ids) async {
    final file = File('$_data/subjects/$subject/plan.json');
    final watch = Stopwatch()..start();
    var last = '';
    var found = Verdict.wait;
    while (true) {
      var state = '';
      try {
        final plan = _read(file);
        state = [
          for (final row in _rows(plan, ids))
            '${row.id}=${row.status}/${row.cards}',
        ].join(' ');
        found = verdict(plan, ids, watch.elapsed);
      } on Object catch (error) {
        // No fault of the plan may end this loop: the lock would stay off.
        state = 'cannot read the plan: $error';
        found = watch.elapsed >= idleLimit ? Verdict.stuck : Verdict.wait;
      }
      if (state != last) _tell(state);
      last = state;
      if (found != Verdict.wait) break;
      await Future<void>.delayed(poll);
    }
    _tell('${found.name} -> starting the lock');
    await _ctl(['start', ..._units]);
    final active = '${(await _ctl(['is-active', _units.first])).stdout}'.trim();
    _tell('timer=$active');
    return active == 'active' && found == Verdict.ready;
  }
}

/// Starts this program again with [args], on its own, with its words in [log].
Future<void> _detach(List<String> args, String log) async {
  File(log).parent.createSync(recursive: true);
  await Process.start('/bin/sh', [
    ...['-c', r'log=$1; shift; exec "$@" >>"$log" 2>&1', 'sh', log],
    ...[Platform.resolvedExecutable, Platform.script.toFilePath(), ...args],
  ], mode: ProcessStartMode.detached);
}

Future<void> main(List<String> args) async {
  final action = LcModule(
    home: Platform.environment['HOME']!,
    repo: File.fromUri(Platform.script).parent.parent.parent.path,
  );
  try {
    switch (args) {
      case ['add', ...final rest]:
        await action.add(parseAdd(rest), _detach);
      case ['rearm', final subject, final id, ...final more]:
        exit(await action.rearm(subject, [id, ...more]) ? 0 : 1);
      default:
        throw const Refused(_usage);
    }
  } on Refused catch (error) {
    stderr.writeln(error);
    exit(2);
  }
}
