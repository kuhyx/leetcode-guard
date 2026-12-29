/// Keeps LeetCode cookies, but only once LeetCode has accepted them.
///
/// A dead session answers with nulls instead of an error, so nothing is saved
/// unless a live question comes back with a status. The values are read from
/// standard input: a token in the shell history outlives its session.
library;

import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';
import 'package:leetcode_guard/guard/live_solved.dart';
import 'package:leetcode_guard/guard/queries.dart';
import 'package:leetcode_guard/guard/safe_file.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The oldest problem, so the one least likely to be withdrawn: the question
/// must only fail because of the cookies.
const _probeSlug = 'two-sum';

/// Whether LeetCode knows the session behind [post], and a sentence about it.
Future<(bool, String)> verifyCookies(Post post) async {
  final answer = await post(statusQuery, slugVariables(_probeSlug));
  if (answer.transportError case final error?) {
    return (false, 'could not reach LeetCode: $error');
  }
  if (answer.errors.isNotEmpty) {
    return (false, 'LeetCode rejected the query: ${answer.errors.join('; ')}');
  }
  if (parseStatus(answer.data) == null) {
    return (
      false,
      'LeetCode answered but did not recognise the session -- status came '
          'back null, which is what an expired or mistyped cookie looks like',
    );
  }
  return (true, 'LeetCode recognised the session');
}

/// Saves [cookies] in [path] for the owner only; false when that fails.
bool writeCookies(String path, Cookies cookies) {
  try {
    writeAtomically(
      path,
      plainJson({sessionCookie: cookies.session, csrfCookie: cookies.csrf}),
    );
  } on FileSystemException catch (error) {
    guardLog('could not write cookies to $path: $error');
    return false;
  }
  return true;
}

/// What became of cookies that [keepCookies] was given: whether LeetCode
/// accepted them, whether they are saved now, and a sentence about it.
typedef Kept = ({bool accepted, bool saved, String reason});

/// Checks [cookies] live and saves them in [path] only if they work.
Future<Kept> keepCookies(
  String path,
  Cookies cookies, {
  Duration timeout = const Duration(seconds: 15),
  Uri? address,
}) async {
  final client = LeetCodeClient(
    cookies: cookies,
    address: address,
    timeout: timeout,
  );
  final (ok, reason) = await verifyCookies(client.post);
  client.close();
  if (!ok) return (accepted: false, saved: false, reason: reason);
  if (!writeCookies(path, cookies)) {
    return (
      accepted: true,
      saved: false,
      reason: 'verified, but could not write $path',
    );
  }
  return (accepted: true, saved: true, reason: '$reason; saved to $path');
}

/// Asks for the two cookies, checks them live, and saves them in [path] only if
/// they work. True when they were saved.
///
/// [reader] gives one typed line, null at the end of the input. [address]
/// is where the check goes, LeetCode when not given.
Future<bool> login(
  String path, {
  Duration timeout = const Duration(seconds: 15),
  Uri? address,
  String? Function()? reader,
  void Function(String text)? write,
}) async {
  final out = write ?? stdout.write;
  String ask(String label) {
    out('Paste $label (DevTools -> Application -> Cookies): ');
    return ((reader ?? stdin.readLineSync)() ?? '').trim();
  }

  final session = ask(sessionCookie);
  final csrf = ask(csrfCookie);
  if (session.isEmpty || csrf.isEmpty) {
    out('\nboth values are required -- nothing was written\n');
    return false;
  }
  out('\nverifying with LeetCode...\n');
  final kept = await keepCookies(
    path,
    (session: session, csrf: csrf),
    timeout: timeout,
    address: address,
  );
  if (!kept.accepted) {
    out('REFUSED: ${kept.reason}\n');
    out('nothing was written -- any existing cookie file is untouched\n');
    return false;
  }
  out('${kept.reason}\n');
  return kept.saved;
}
