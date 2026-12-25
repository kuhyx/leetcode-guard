/// The LeetCode sign-in, which the guard can do without (`_auth.py`).
///
/// Cookies only tell which problems are already solved, so that the list can
/// leave them out. They never decide whether a solve counts.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';

/// The name of the session cookie, on LeetCode and in the file.
const sessionCookie = 'LEETCODE_SESSION';

/// The name of the cookie that goes back as a header too.
const csrfCookie = 'csrftoken';

/// A LeetCode session.
typedef Cookies = ({String session, String csrf});

/// The cookies, if any, and a sentence for the screen that says so.
class SignIn {
  /// A sign-in in the state [note] tells about.
  const new(this.note, {this.cookies});

  /// Reads the cookies from [path]; signed out on any problem.
  factory load(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      return const SignIn(
        'Not signed in -- problems you have already solved are NOT filtered '
        'out of this list.',
      );
    }
    final Object? read;
    try {
      read = jsonDecode(file.readAsStringSync());
    } on Exception catch (error) {
      guardLog('cannot read cookies from $path: $error');
      return SignIn(
        'Cookie file $path is unreadable -- continuing signed out.',
      );
    }
    if (read is! Map<String, Object?>) {
      guardLog('cookie file $path is not a JSON object');
      return SignIn(
        'Cookie file $path is not a JSON object -- continuing signed out.',
      );
    }
    if (read
        case {
          sessionCookie: final String session,
          csrfCookie: final String csrf,
        }
        when session.isNotEmpty && csrf.isNotEmpty) {
      return SignIn(
        "Cookies loaded -- LeetCode's own solved-filter applies only while it "
        'still accepts them.',
        cookies: (session: session, csrf: csrf),
      );
    }
    guardLog('cookie file $path is missing $sessionCookie and/or $csrfCookie');
    return SignIn(
      'Cookie file $path is missing $sessionCookie/$csrfCookie -- continuing '
      'signed out.',
    );
  }

  /// The state once LeetCode has refused the cookies. A missing file has to be
  /// made, an old session has to be pasted again.
  static const rejected = SignIn(
    'LeetCode rejected the stored session (it expires about every two weeks) '
    '-- already-solved problems are NOT filtered out. Re-paste '
    '$sessionCookie and $csrfCookie to fix.',
  );

  /// The credentials; null when signed out.
  final Cookies? cookies;

  /// What the lock says about it.
  final String note;
}
