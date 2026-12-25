import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/coach_files.dart';
import 'package:leetcode_guard/guard/coach_log.dart';
import 'package:leetcode_guard/guard/coach_reviews.dart';
import 'package:leetcode_guard/guard/coach_view.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

Coach coachOf(Json row) {
  final listed = {
    for (final MapEntry(:key, :value) in (row['listed']! as Json).entries)
      key: (value! as List<Object?>).cast<Json>(),
  };
  return Coach(
    loadClusters: () => listed,
    clusterProgress: (_) => (row['stats']! as Json).cast<String, Json>(),
    dueRetests: (_) => (row['retests']! as List<Object?>).cast<Json>(),
    retestCommand: (slug) => 'retest $slug',
    howTo: (first) => {'first': first},
  );
}

/// The stub `scripts/dart_parity_coach.py` puts in the coach's place.
final stub = Coach(
  loadClusters: () => {},
  clusterProgress: (_) => throw const FileSystemException('no'),
  dueRetests: (_) => [],
  retestCommand: (slug) => slug,
  howTo: (_) => {'a': 1},
);

void main() {
  test('the logs are read as Python reads them', () {
    catchLog();
    for (final (index, row) in golden('coach_log').cast<Json>().indexed) {
      final folder = tempHome().coachSessions;
      Directory(folder).createSync(recursive: true);
      for (final MapEntry(:key, :value) in (row['files']! as Json).entries) {
        File('$folder/$key')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(base64Decode(value! as String));
      }
      expect(
        jsonEncode(readCoach(folder, stub)),
        jsonEncode(row['coach']),
        reason: 'row $index',
      );
      expect(
        reviewedSlugs(folder).toList()..sort(),
        unorderedEquals(row['reviewed']! as List<Object?>),
        reason: 'row $index',
      );
    }
  });

  test('text is ordered by code point, a prefix first', () {
    expect(compareText('ab', 'a'), isPositive);
    expect(compareText('a', 'ab'), isNegative);
    expect(compareText('\u{1f600}', '\ue000'), isPositive);
    expect(compareText('a', 'a'), 0);
  });

  test('a missing folder is known to be empty', () {
    final folder = tempHome().coachSessions;
    final log = catchLog();
    expect(readCoach(folder, stub)!['problems'], isEmpty);
    log.clear();
    expect(reviewedSlugs(folder), isEmpty);
    expect(log, isEmpty);
  });

  test('a folder that cannot be listed clears nothing', () {
    final folder = tempHome().coachSessions;
    put(folder, 'a file, not a folder');
    final log = catchLog();
    expect(reviewedSlugs(folder), isEmpty);
    expect(log.single, contains('could not check'));
    expect(readCoach(folder, stub)!['problems'], isEmpty);
  });

  test('the blocks are what Python makes of the coach', () {
    for (final row in golden('coach_view').cast<Json>()) {
      final coach = coachOf(row);
      expect(
        jsonEncode(coach.clusters('unused')),
        jsonEncode(row['clusters_view']),
      );
      expect(
        jsonEncode(coach.retests('unused')),
        jsonEncode(row['retests_view']),
      );
      expect(jsonEncode(coach.howToBlock()), jsonEncode(row['how_to_view']));
    }
  });

  test('a problem without an id fails its block only', () {
    final coach = coachOf({
      'listed': {
        'a': [
          {'slug': 'x'},
        ],
      },
      'stats': {'a': <String, Object?>{}},
      'retests': <Object?>[],
    });
    final log = catchLog();
    final read = readCoach(tempHome().coachSessions, coach)!;
    expect(read['clusters'], isNull);
    expect(read['retests_due'], isEmpty);
    expect(log.join(), contains('derivation failed'));
  });
}
