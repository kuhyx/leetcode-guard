import 'dart:io';

import 'package:leetcode_guard/guard/agent_proof.dart';
import 'package:leetcode_guard/guard/lock_claims.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

typedef _Row = Map<String, dynamic>;

Claim _claim(String text) => Claim.fromJson(text)!;

void main() {
  test('reads and writes claims as Python does', () {
    for (final row in golden('claim_parsing').cast<_Row>()) {
      final text = row['text'] as String;
      expect(Claim.fromJson(text)?.toJson(), row['claim'], reason: text);
    }
  });

  test('takes what Python str() makes of a list as JSON', () {
    final claim = _claim(
      '{"app": [1], "rank": 1, "pid": 2, "started": "s", "grab": "none", '
      '"disable_vt": 0, "instance_id": "i"}',
    );
    expect(claim.app, '[1]');
  });

  test('queues claims as Python does', () {
    final row = golden('claim_ordering').single as _Row;
    final claims = [
      for (final text in (row['given'] as List).cast<String>()) _claim(text),
    ]..sort(Claim.order);
    expect([for (final c in claims) c.toJson()], row['sorted']);
  });

  test('writes the start as Python does', () {
    for (final row in golden('claim_times').cast<_Row>()) {
      final time = DateTime.fromMicrosecondsSinceEpoch(
        row['micros'] as int,
        isUtc: true,
      );
      expect(utcIso(time), row['text']);
    }
  });

  test("finds Python's runtime folder", () {
    for (final row in golden('claim_folders').cast<_Row>()) {
      final env = (row['env'] as Map).cast<String, String>();
      expect(
        defaultRuntimeDir(env, 77),
        (row['dir'] as String).replaceAll('UID', '77'),
        reason: '$env',
      );
    }
    final uid = Process.runSync('id', ['-ru']).stdout.toString().trim();
    expect(defaultRuntimeDir(const {}), '/tmp/gatelock-$uid');
  });

  test('lists the held claims and removes the dead ones', () {
    final folder = tempHome().home;
    expect(liveClaims('$folder/none'), isEmpty);
    String text(String app, int rank) => Claim(
      app: app,
      rank: rank,
      pid: 1,
      started: 's',
      grab: 'global',
      disableVt: true,
      instanceId: app,
    ).toJson();
    final held = <FileLock>[];
    for (final (name, content) in [
      ('a', text('low', 1)),
      ('b', text('twin', 5)),
      ('c', text('twin2', 5)),
      ('d', 'half'),
    ]) {
      put('$folder/$name.json', content);
      held.add(FileLock.tryTake('$folder/$name.json')!);
    }
    File('$folder/e.json').writeAsBytesSync([0xff, 0xfe, 0x80]);
    held.add(FileLock.tryTake('$folder/e.json')!);
    put('$folder/dead.json', text('dead', 9));
    put('$folder/other.txt', 'kept');
    Directory('$folder/f.json').createSync();
    addTearDown(() {
      for (final lock in held) {
        lock.release();
      }
    });
    expect(
      [for (final c in liveClaims(folder)) c.app],
      ['twin', 'twin2', 'low'],
    );
    expect(File('$folder/dead.json').existsSync(), isFalse);
    expect(File('$folder/other.txt').existsSync(), isTrue);
  });

  test('does not remove a file made anew under a dead name', () {
    final path = '${tempHome().home}/c.json';
    put(path, 'old');
    final lock = FileLock.tryTake(path, create: false)!;
    addTearDown(lock.release);
    File(path).deleteSync();
    put(path, 'new');
    reapDead(lock, path);
    expect(File(path).readAsStringSync(), 'new');
    File(path).deleteSync();
    reapDead(lock, path);
    expect(
      () => FileLock.tryTake(path, create: false),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('leaves a dead claim it may not remove', () {
    final folder = '${tempHome().home}/d';
    put('$folder/c.json', 'x');
    Process.runSync('chmod', ['500', folder]);
    addTearDown(() => Process.runSync('chmod', ['700', folder]));
    expect(liveClaims(folder), isEmpty);
    expect(File('$folder/c.json').existsSync(), isTrue);
  });

  test('honours the releases Python honours', () {
    for (final row in golden('agent_proofs').cast<_Row>()) {
      final root = tempHome().home;
      put('$root/stat', 'cpu 1\nbtime ${row['boot']}\n');
      for (final MapEntry(key: pid, :value) in (row['tree'] as Map).entries) {
        final [parent as int, started as int, exe as String] = value as List;
        final fields = ['S', '$parent', ...List.filled(17, '0')];
        put(
          '$root/$pid/stat',
          '$pid (a ) b) ${fields.join(' ')} ${started * 100} 0\n',
        );
        if (exe.isNotEmpty) Link('$root/$pid/exe').createSync(exe);
      }
      final log = catchLog();
      final proof = AgentProof(
        root: root,
        claudeDir: '/opt/claude/versions',
        ticks: 100,
        now: () =>
            DateTime.fromMillisecondsSinceEpoch((row['now'] as int) * 1000),
      );
      final claims = [
        for (final text in (row['claims'] as List).cast<String>()) _claim(text),
      ];
      expect(
        [for (final c in proof.honoured(claims)) c.instanceId],
        row['kept'],
        reason: '$row',
      );
      proof.honoured(claims);
      expect(log, row['log'], reason: 'each refusal is said once');
    }
  });

  test('refuses when the processes cannot be read', () {
    final root = tempHome().home;
    final log = catchLog();
    const lock = Claim(
      app: 'l',
      rank: 1,
      pid: 1,
      started: '2026-12-25T00:00:00+00:00',
      grab: 'global',
      disableVt: true,
      instanceId: 'L',
    );
    Claim asks(String id) => Claim(
      app: agentApp,
      rank: 9000,
      pid: 10,
      started: 's',
      grab: 'none',
      disableVt: false,
      instanceId: id,
      released: 'L',
    );
    void refused(String id) {
      final proof = AgentProof(root: root, claudeDir: '/c');
      expect(proof.honoured([asks(id), lock]), [lock]);
      expect(log.last, contains('is not run by a Claude agent'));
    }

    refused('no stat');
    put('$root/stat', 'cpu 1\n');
    refused('no btime');
    put('$root/stat', 'btime 5\n');
    refused('no process');
    for (final stat in ['10 x', '10 (a) S 1', '10 (a) ${'x ' * 21}']) {
      put('$root/10/stat', stat);
      refused(stat);
    }
    expect(AgentProof().ticks, 100);
  });
}
