import 'dart:io';

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/cli_commands.dart';
import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/open_cli.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/status_cli.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';
import 'status2_home.dart';

/// LeetCode as the table of a golden row.
Post _post(Map<String, dynamic> wire) => (query, variables) async {
  final slug = variables['titleSlug'];
  final name = wire.keys.firstWhere((name) {
    if (slug == null) return query.contains(name);
    final [kind, ...about] = name.split(' ');
    return query.contains(kind) && about.join(' ') == slug;
  });
  final said = wire[name] as Map<String, dynamic>;
  return Answer(
    data: said['data'] as Json?,
    errors: (said['errors'] as List? ?? const []).cast(),
    transportError: said['transport_error'] as String?,
  );
};

/// [text] with the golden's times, written in UTC, in this machine's zone.
String _here(String text, DateTime now) {
  String local(DateTime time) => isoLocal(time).replaceFirst('T', ' ');
  return text
      .replaceAllMapped(
        RegExp(r'^  (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)  ', multiLine: true),
        (found) =>
            '  ${local(DateTime.parse('${found[1]}Z')).substring(0, 19)}  ',
      )
      .replaceAllMapped(
        RegExp(r'as of (\d{4}-\d\d-\d\d \d\d:\d\d)'),
        (found) =>
            'as of ${local(DateTime.parse('${found[1]}Z')).substring(0, 16)}',
      )
      .replaceAll(
        'locked tonight at 12:00',
        'locked tonight at ${local(now).substring(11, 16)}',
      );
}

void main() {
  test('every printing command says and writes what Python does', () async {
    catchLog();
    for (final row in golden('status2_commands').cast<Map<String, dynamic>>()) {
      final home = homeOf(row);
      final now = momentOf(row);
      final post = _post(row['wire'] as Map<String, dynamic>);
      final lines = <String>[];
      final commands = Commands(
        files: home,
        paths: pathsOf(home),
        key: row['signed'] as bool ? goldenKey : null,
        now: now,
        out: (text) => lines.add('$text\n'),
        open: (files) => (
          post: post,
          signIn: SignIn.load(files.config('cookies.json')),
          username: loadUsername(files.config('username')),
        ),
        nightStamp: '${home.home}/plan/stamp',
      );
      final [pushed, count, merged, reason] = row['sync'] as List;
      final runs = [
        commands.probe,
        for (final asked in (row['asked'] as List).cast<Json>())
          () => commands.status(
            by: asked['by'] as String?,
            price: asked['price'] as int?,
            goals: (asked['goals'] as List?)?.cast(),
          ),
        commands.check,
        commands.cacheStatements,
        () => commands.sync(
          () async => (
            pushed: pushed as bool,
            recordCount: count as int,
            mergedIn: merged as int,
            reason: reason as String,
          ),
        ),
        for (final args in [
          <String>[],
          ['--state'],
        ])
          () => statusCli(
            args,
            files: home,
            paths: pathsOf(home),
            key: row['signed'] as bool ? goldenKey : null,
            now: now,
            out: (text) => lines.add('$text\n'),
            systemctl: (_) async => null,
            which: (_) => null,
          ),
      ];
      for (final (index, run) in runs.indexed) {
        lines.clear();
        final code = await run();
        final [text, wanted] = (row['said'] as List)[index] as List;
        expect(
          lines.join().replaceAll(home.home, '<home>'),
          _here(text as String, now),
        );
        expect(code, wanted);
      }
      const names = ['pool_cache', 'statements_cache', 'progress_cache'];
      expect([
        for (final name in names)
          if (File(home.data('$name.json')) case final file
              when file.existsSync())
            file.readAsStringSync()
          else
            null,
      ], row['written']);
      for (final opened in (row['opened']! as List).cast<Json>()) {
        final works = opened['tutor']! as bool;
        final started = <List<String>>[];
        expect(
          await openCli(
            files: home,
            paths: pathsOf(home),
            key: row['signed'] as bool ? goldenKey : null,
            now: now,
            spawn: (command) async {
              started.add(command);
              return Child();
            },
            which: (name) =>
                name == 'xdg-open' || (name == 'tutor' && works) ? name : null,
            environment: const {},
          ),
          opened['code'],
        );
        expect(started, [
          for (final [kind as String, what as String]
              in (opened['calls']! as List).cast<List<dynamic>>())
            if (kind == 'url')
              ['xdg-open', what]
            else if (works)
              ['tutor', '--route', what],
        ]);
      }
    }
  });

  test('a sign-in with nothing typed is refused', () async {
    final home = tempHome();
    final commands = Commands(
      files: home,
      paths: pathsOf(home),
      key: null,
      now: goldenNow,
      out: (_) {},
    );
    expect(await commands.login(reader: () => null, write: (_) {}), 1);
  });

  test('there is nothing to open without a cached list', () async {
    catchLog();
    final home = tempHome();
    expect(
      await openCli(
        files: home,
        paths: pathsOf(home),
        key: null,
        now: goldenNow,
        which: (_) => null,
      ),
      1,
    );
  });
}
