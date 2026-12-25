/// The profile mirror, and when LeetCode is asked again
/// (`_profile_cache.py`).
///
/// It is fetched at most every [profileTtlSeconds], or at once when the credit
/// count moved: LeetCode answers a rate limit like an expired session, so a
/// fetch per push could make the gate's own probe say "could not check".
library;

import 'dart:io';

import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/profile.dart';
import 'package:leetcode_guard/guard/progress.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// How long a fetched profile is served.
const int profileTtlSeconds = 15 * 60;

const _version = 1;

/// Writes the mirror; false, with a line in the log, when it cannot.
bool writeProfileCache(String path, Profile profile) {
  final text = plainJson({
    'version': _version,
    'fetched_at': profile.fetchedAt,
    'credits': profile.creditCount,
    'solved': profile.solved,
    'total': profile.total,
    'calendar': profile.calendar,
    'acceptance_rate': profile.acceptanceRate,
  });
  try {
    File(path).parent.createSync(recursive: true);
    writeAtomically(path, text);
  } on FileSystemException catch (error) {
    guardLog('could not write profile cache to $path: $error');
    return false;
  }
  return true;
}

Map<String, int>? _counts(Object? raw) {
  if (raw case {
    'Easy': final int easy,
    'Medium': final int medium,
    'Hard': final int hard,
  }) {
    return {'Easy': easy, 'Medium': medium, 'Hard': hard};
  }
  return null;
}

Profile? _profileFrom(Json raw) {
  final fetchedAt = raw['fetched_at'];
  final credits = raw['credits'];
  final rate = raw['acceptance_rate'];
  final solved = _counts(raw['solved']);
  final total = _counts(raw['total']);
  // A null calendar is a valid one; anything else must be all counts.
  final days = raw['calendar'];
  final calendarOk =
      days == null || (days is Json && days.values.every((v) => v is int));
  if (fetchedAt is! num ||
      credits is! int ||
      rate is! double? ||
      solved == null ||
      total == null ||
      !calendarOk) {
    return null;
  }
  return Profile(
    solved: solved,
    total: total,
    calendar: days is Json ? days.cast<String, int>() : null,
    acceptanceRate: rate,
    fetchedAt: fetchedAt.toDouble(),
    creditCount: credits,
  );
}

/// The mirrored profile, or null when there is no usable file.
Profile? readProfileCache(String path) {
  final raw = readJsonObject(path);
  if (raw == null) return null;
  // Python holds `True == 1`.
  final version = raw['version'];
  final profile = version == _version || version == true
      ? _profileFrom(raw)
      : null;
  if (profile == null) {
    guardLog('profile cache at $path is not a usable version-$_version object');
  }
  return profile;
}

/// The profile to publish: the mirror if fresh, else one fetch, which rewrites
/// this mirror and the progress one. A failed fetch gives the dated mirror.
/// [open] makes the client, and only when one is needed.
Future<Profile?> refreshProfile(
  GuardFiles files, {
  required double now,
  required int creditCount,
  Asker Function()? open,
}) async {
  final path = files.data('profile_cache.json');
  final cached = readProfileCache(path);
  if (cached != null && cached.creditCount == creditCount) {
    final age = now - cached.fetchedAt;
    if (age >= 0 && age < profileTtlSeconds) return cached;
  }
  final client = open == null ? openLeetCode(files) : open();
  final answer = await client.post(
    profileQuery,
    progressVariables(client.username),
  );
  final fresh = answer.ok
      ? parseProfile(answer.data, fetchedAt: now, creditCount: creditCount)
      : null;
  final progress = parseProgress(answer.data, fetchedAt: now);
  if (fresh == null || progress == null) {
    final transport = answer.transportError ?? '';
    final errors = answer.errors.join(', ');
    final why = transport.isNotEmpty
        ? transport
        : (errors.isNotEmpty ? errors : 'unreadable payload');
    final served = cached == null ? 'nothing' : 'the dated mirror';
    guardLog(
      "could not refresh the LeetCode profile for '${client.username}' "
      '($why); serving $served',
    );
    return cached;
  }
  writeProfileCache(path, fresh);
  writeProgressCache(files.data('progress_cache.json'), progress);
  return fresh;
}
