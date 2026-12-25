/// The one-minute harvester's `history:` line (`_history_sync.py`).
///
/// Each run copies one problem: at most one page of its list plus
/// [codeBudget] reads of one submission, so that LeetCode's rate limit, which
/// looks like an expired session, is never provoked. For display only, like the
/// files it writes: nothing that decides may import this library, and it never
/// saves the ledger.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/attempt_store.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/history_queries.dart';
import 'package:leetcode_guard/guard/history_store.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/ledger_entry.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// Reads of one submission per run.
const codeBudget = 5;

/// Slug to the newest submission on it that this machine knows of.
Map<String, int> _activity(GuardFiles files, HmacKey? key) {
  final newest = <String, int>{};
  void note(Object? slug, int at) {
    if (slug is String && validHistorySlug(slug)) {
      newest[slug] = max(at, newest[slug] ?? 0);
    }
  }

  for (final record in AttemptStore.of(files).load().values) {
    for (final submission in record.submissions.values) {
      note(record.slug, submission.at);
    }
  }
  final digits = RegExp(r'^[0-9]+$');
  for (final entry in Ledger.load(files.ledger, key).ofKind(Kind.credit)) {
    if (entry.detail['submitted_at'] case final String raw
        when digits.hasMatch(raw)) {
      if (int.tryParse(raw) case final at?) {
        note(entry.detail['title_slug'], at);
      }
    }
  }
  return newest;
}

/// The mirror due now and the page offset to fetch (null: reads only).
(Mirror, int?)? _pick(GuardFiles files, Map<String, int> activity) {
  final slugs = activity.keys.toList()
    ..sort((a, b) {
      final newer = activity[b]!.compareTo(activity[a]!);
      return newer != 0 ? newer : a.compareTo(b);
    });
  (Mirror, int?)? owingPage;
  (Mirror, int?)? owingReads;
  for (final slug in slugs) {
    final mirror = loadMirror(files, slug);
    if (activity[slug]! > max(mirror.newest(), mirror.fetchedAt)) {
      return (mirror, 0);
    }
    if (!mirror.complete) {
      owingPage ??= (mirror, mirror.nextOffset);
    } else if (mirror.owed().isNotEmpty) {
      owingReads ??= (mirror, null);
    }
  }
  return owingPage ?? owingReads;
}

/// Merges one page and moves the backfill cursor.
void _mergePage(Mirror mirror, int offset, HistoryPage page) {
  // Over a first page with nothing already known: the gap between it and the
  // old mirror is owed again.
  final allNew = !page.rows.any(
    (row) => mirror.rows.containsKey(row.submissionId),
  );
  mirror.merge(page.rows);
  if (!page.hasNext) {
    mirror
      ..complete = true
      ..nextOffset = 0;
  } else if (offset != 0) {
    mirror.nextOffset = offset + historyPageSize;
  } else if (allNew) {
    mirror
      ..complete = false
      ..nextOffset = max(mirror.nextOffset, historyPageSize);
  }
}

/// Copies one due problem and says what happened, for the journal: `idle`,
/// `<slug>: could not check`, or
/// `<slug>: 7 submissions, 5 with code, 3/4 failed with detail`.
///
/// [post] is asked only when something is due. Throws a `FileSystemException`
/// when the mirror cannot be written.
Future<String> historyLine(
  GuardFiles files,
  Post post, {
  required DateTime now,
  HmacKey? key,
}) async {
  final due = _pick(files, _activity(files, key));
  if (due == null) return 'idle';
  final (mirror, offset) = due;
  if (offset != null) {
    final page = await fetchPage(post, mirror.slug, offset);
    if (page == null) return '${mirror.slug}: could not check';
    _mergePage(mirror, offset, page);
    mirror.fetchedAt = now.millisecondsSinceEpoch ~/ 1000;
  }
  for (final id in mirror.owed().take(codeBudget)) {
    mirror.setDetail(id, await fetchDetail(post, id));
  }
  saveMirror(files, mirror);
  final count = mirror.rows.length;
  final line =
      '${mirror.slug}: $count submission${count == 1 ? '' : 's'}, '
      '${mirror.withCode()} with code';
  final (held, failed) = mirror.withFailure();
  return failed == 0 ? line : '$line, $held/$failed failed with detail';
}
