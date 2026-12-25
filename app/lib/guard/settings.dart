/// The LeetCode name in the settings, and the client made of them
/// (`_settings.py`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/cookies.dart';
import 'package:leetcode_guard/guard/files.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/leetcode_client.dart';

/// The LeetCode name when no file says another.
const defaultUsername = 'kuchy';

/// The name in the file [path], or [defaultUsername]. A wrong name is no fault
/// here: LeetCode then says that the user does not exist.
String loadUsername(String path) {
  final file = File(path);
  if (!file.existsSync()) return defaultUsername;
  final String text;
  try {
    text = file.readAsStringSync().trim();
  } on FileSystemException catch (error) {
    guardLog(
      'cannot read the username from $path ($error) -- using '
      "'$defaultUsername'",
    );
    return defaultUsername;
  }
  if (text.isEmpty) {
    guardLog('$path is empty -- using the default username');
    return defaultUsername;
  }
  return const LineSplitter().convert(text).first.trim();
}

/// What one run needs to ask LeetCode.
typedef Asker = ({Post post, SignIn signIn, String username});

/// The client, the sign-in and the name that [files] tell of. No cookies are
/// no error: only the list of solved problems needs them.
Asker openLeetCode(GuardFiles files) {
  final signIn = SignIn.load(files.config('cookies.json'));
  return (
    post: LeetCodeClient(cookies: signIn.cookies).post,
    signIn: signIn,
    username: loadUsername(files.config('username')),
  );
}
