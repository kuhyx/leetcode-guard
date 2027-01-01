import 'dart:io';

import 'package:test/test.dart';

import '../support/script_box.dart';

const _skillText = '---\nname: leetcode\n---\n';

void main() {
  late String home;
  late String coach;
  late String skill;
  late String command;
  setUp(() {
    home = tempHome();
    // A stand-in for the coach folder of the repo.
    coach = tempHome();
    put('$coach/SKILL.md', _skillText);
    skill = '$home/.claude/skills/leetcode';
    command = '$home/.local/bin/leetcode';
  });

  Future<Ended> linkCoach({bool built = true, bool override = true}) {
    if (built) fakeCoach(home);
    return run(
      ['$repo/scripts/link_leetcode_coach.sh'],
      env: {
        'HOME': home,
        'PATH': '/usr/bin:/bin',
        if (override) 'LEETCODE_COACH_DIR': coach,
      },
    );
  }

  test('a fresh home gets the links, and a rerun changes nothing', () async {
    final ended = await linkCoach();
    expect(ended.code, 0, reason: ended.err);
    expect(FileSystemEntity.isLinkSync(skill), isTrue);
    expect(resolved(skill), coach);
    expect(resolved(command), '$repo/scripts/leetcode');
    expect(resolved('$command-coach'), '$home/$liveCoach');
    expect((await linkCoach()).code, 0);
  });

  test('an old skill folder is kept outside skills/', () async {
    put('$skill/SKILL.md', _skillText);
    put('$skill/leetcode_repl.py', '');
    link(command, '$skill/leetcode');
    final ended = await linkCoach();
    expect(ended.code, 0, reason: ended.err);
    final backups = [
      for (final name in names('$home/.claude/backups'))
        if (name.startsWith('skill-leetcode-')) name,
    ];
    expect(backups, hasLength(1));
    final kept = '$home/.claude/backups/${backups.single}/leetcode_repl.py';
    expect(File(kept).existsSync(), isTrue);
    expect(names('$home/.claude/skills'), ['leetcode']);
    expect(resolved(skill), coach);
    expect(resolved(command), '$repo/scripts/leetcode');
  });

  test('a link that leads elsewhere is changed, its target is not', () async {
    Directory('$home/elsewhere').createSync();
    link(skill, '$home/elsewhere');
    expect((await linkCoach()).code, 0);
    expect(resolved(skill), coach);
    expect(names('$home/elsewhere'), isEmpty);
  });

  test('a folder that it did not make is refused', () async {
    put('$skill/notes.txt', 'mine');
    final ended = await linkCoach();
    expect(ended.code, 1);
    expect(ended.err, contains('not replacing it'));
    expect(read('$skill/notes.txt'), 'mine');
    expect(FileSystemEntity.isLinkSync(skill), isFalse);
  });

  test('a file at the place of the command is refused', () async {
    put(command, '#!/bin/sh\n');
    expect((await linkCoach()).code, 1);
    expect(FileSystemEntity.isLinkSync(command), isFalse);
  });

  test('without an override it links coach/ of the repo', () async {
    final ended = await linkCoach(override: false);
    expect(ended.code, 0, reason: ended.err);
    expect(resolved(skill), '$repo/coach');
    expect(runs('$repo/scripts/leetcode'), isTrue);
  });

  test('without a built program nothing is linked', () async {
    final ended = await linkCoach(built: false);
    expect(ended.code, 1);
    expect(ended.err, contains('no program at'));
    expect(Directory('$home/.claude').existsSync(), isFalse);
  });
}
