/// The problems LeetCode has, as last fetched (`_problem.py`,
/// `_pool_cache.py`).
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// One problem, as LeetCode's list has it.
class Problem {
  /// A problem with its [topics] as LeetCode's tags.
  const new({
    required this.slug,
    required this.difficulty,
    required this.acceptance,
    this.number = '',
    this.title = '',
    this.paidOnly = false,
    this.status,
    this.topics = const [],
  });

  /// Reads one row; null, with a line in the log, when it is of no use. One
  /// bad row costs that problem, never the whole list.
  static Problem? parse(Object? row) {
    if (row
        case {
          'titleSlug': final String slug,
          'acRate': final num acceptance,
          'difficulty': final String difficulty,
        }
        when slug.isNotEmpty) {
      final tags = row['topicTags'];
      final status = row['status'];
      return Problem(
        slug: slug,
        difficulty: difficulty,
        acceptance: acceptance.toDouble(),
        number: '${row['frontendQuestionId'] ?? ''}',
        title: _oneLine('${row['title'] ?? slug}'),
        paidOnly: row['paidOnly'] == true,
        status: status is String ? status : null,
        topics: [
          if (tags is List)
            for (final tag in tags)
              if (tag case {'slug': final String topic}) topic,
        ],
      );
    }
    guardLog('an unusable problem is left out: $row');
    return null;
  }

  static const _titleLength = 120;

  /// A title is drawn on one line whatever LeetCode sends.
  static String _oneLine(String title) {
    final flat = title.trim().split(RegExp(r'\s+')).join(' ').runes;
    return flat.length <= _titleLength
        ? String.fromCharCodes(flat)
        : '${String.fromCharCodes(flat.take(_titleLength - 1))}\u2026';
  }

  /// The name in its address.
  final String slug;

  /// LeetCode's word: `Easy`, `Medium` or `Hard`.
  final String difficulty;

  /// How many of the answers sent in are accepted, in percent.
  final double acceptance;

  /// The number LeetCode shows; not always one.
  final String number;

  /// Its title, on one line.
  final String title;

  /// Whether only paying members can open it.
  final bool paidOnly;

  /// `ac`, `notac`, or null: never tried, or nobody was signed in.
  final String? status;

  /// LeetCode's tags.
  final List<String> topics;

  /// The row [parse] reads; the file and the network have one form.
  Map<String, Object?> toJson() => {
    'frontendQuestionId': number,
    'title': title,
    'titleSlug': slug,
    'difficulty': difficulty,
    'acRate': acceptance,
    'paidOnly': paidOnly,
    'status': status,
    'topicTags': [
      for (final topic in topics) {'slug': topic},
    ],
  };
}

/// All problems, and what is known about the list itself.
class ProblemPool {
  /// A list fetched at [fetchedAt], in seconds since 1970.
  const new({
    required this.problems,
    required this.fetchedAt,
    required this.complete,
    this.verified = false,
  });

  /// The list in [path]; null, with a line in the log, when there is none that
  /// can be read. One that is not signed is still good enough to show.
  static ProblemPool? load(String path, HmacKey? key) {
    final json = readJsonObject(path);
    if (json == null) return null;
    if (json case {
      'version': _version,
      'fetched_at': final num fetchedAt,
      'problems': final List<Object?> rows,
    }) {
      return ProblemPool(
        problems: [for (final row in rows) ?Problem.parse(row)],
        fetchedAt: fetchedAt.toDouble(),
        complete: json['complete'] == true,
        verified: key != null && key.verify(json),
      );
    }
    guardLog('the problem list at $path has another form, ignored');
    return null;
  }

  static const _version = 1;

  /// An incomplete list is fetched again after this long: until it is whole
  /// nobody can say that a unit is finished.
  static const incompleteRetry = 3600.0;

  /// The problems, in LeetCode's order.
  final List<Problem> problems;

  /// When LeetCode sent it, in seconds since 1970.
  final double fetchedAt;

  /// Whether every page of it came.
  final bool complete;

  /// Whether the file's signature fits; never set by who writes it.
  final bool verified;

  /// Whether the list is younger than [ttl] seconds. One from the future is
  /// not: the clock went back.
  bool isFresh({required double now, required double ttl}) =>
      now >= fetchedAt && now - fetchedAt < ttl;

  /// Whether nothing needs to be fetched. One that is not signed never will
  /// do, so that the next fetch writes it signed.
  bool isCurrent({required double now, required double ttl}) =>
      verified &&
      isFresh(
        now: now,
        ttl: complete || ttl < incompleteRetry ? ttl : incompleteRetry,
      );

  /// Writes the list to [path], signed when there is a key; false (and logged)
  /// when that failed.
  bool save(String path, HmacKey? key) {
    final json = <String, Object?>{
      'version': _version,
      'fetched_at': fetchedAt,
      'complete': complete,
      'problems': [for (final problem in problems) problem.toJson()],
    };
    if (key == null) guardLog('no HMAC key: $path is written unsigned');
    try {
      writeAtomically(path, plainJson({...json, 'hmac': ?key?.sign(json)}));
    } on FileSystemException catch (error) {
      guardLog('could not write the problem list to $path: $error');
      return false;
    }
    return true;
  }
}
