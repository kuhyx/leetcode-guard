/// The three read-only calls the coach borrows from the guard
/// (`leetcode_coach/guard_bridge.py`).
///
/// Each failure is thrown or says it could not check: never a silent
/// "nothing solved".
library;

import 'package:http/http.dart' as http;
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/firebase_session.dart';
import 'package:leetcode_guard/guard/live_solved.dart';
import 'package:leetcode_guard/guard/settings.dart';
import 'package:leetcode_guard/guard/snapshot_rtdb.dart';
import 'package:leetcode_guard/guard/solve_probe.dart';

/// Those of [slugs] that LeetCode says are solved.
Future<Set<String>> solvedSlugs(
  GuardFiles files,
  Iterable<String> slugs, {
  Asker Function(GuardFiles files) open = openLeetCode,
}) async => (await checkSolved(open(files).post, slugs)).solved;

/// The latest accepted answers of the user.
Future<SolveProbe> recentAccepted(
  GuardFiles files, {
  Asker Function(GuardFiles files) open = openLeetCode,
}) {
  final client = open(files);
  return fetchRecentAc(client.post, client.username);
}

/// What gives fresh id tokens of [appName]'s Firebase session, each request
/// taking [timeout] at most. Throws what [FirebaseSessions.connect] throws.
Future<IdToken> phoneIdToken(
  GuardFiles files,
  String appName, {
  required Duration timeout,
  http.Client? network,
  ClientFor? clientFor,
  Mint? mint,
}) async {
  final sessions = FirebaseSessions(
    files,
    TimedClient(network ?? http.Client(), timeout),
  );
  final client = await sessions.connect(
    appName,
    clientFor: clientFor,
    mint: mint,
  );
  return client.auth.idToken;
}
