/// Hands the in-app LeetCode page's sign-in to the PC (the `signin` request),
/// so the PC's cookies can be renewed from the phone.
///
/// Not through the coach's outbox or its on-device fallback: the cookies are
/// never kept on the device, and the request is removed from the database as
/// soon as this is done with it. The PC also removes it before it runs it.
library;

import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/coach/device_id.dart';
import 'package:leetcode_guard/src/coach/ids.dart';
import 'package:leetcode_guard/src/coach/rtdb_transport.dart';
import 'package:leetcode_guard/src/coach/transport.dart';
import 'package:leetcode_guard/src/data/external_launch.dart';

/// The `Cookie` header of leetcode.com in the in-app view, or null.
Future<String?> webViewCookies() =>
    kOpenChannel.invokeMethod<String>('cookies');

/// The value of cookie [name] in a `Cookie` header, or null.
String? cookieNamed(String header, String name) {
  for (final part in header.split(';')) {
    final at = part.indexOf('=');
    if (at < 0 || part.substring(0, at).trim() != name) continue;
    final value = part.substring(at + 1).trim();
    return value.isEmpty ? null : value;
  }
  return null;
}

/// Sends the sign-in and waits for the PC's answer.
class SignInSender {
  /// Over [transport]; the rest are test seams.
  new({
    required this.transport,
    required this.devices,
    this.cookies = webViewCookies,
    this.pause = Future<void>.delayed,
    this.tries = 45,
    UlidGenerator? ulid,
    DateTime Function()? clock,
  }) : _ulid = ulid ?? UlidGenerator(),
       _clock = clock ?? DateTime.now;

  /// The phone's path to the relay.
  final RtdbCoachTransport transport;

  /// This install's `dev`.
  final DeviceIdStore devices;

  /// Reads the page's cookies.
  final Future<String?> Function() cookies;

  /// Waits between two looks for the result.
  final Future<void> Function(Duration) pause;

  /// How many looks before giving up.
  final int tries;

  final UlidGenerator _ulid;
  final DateTime Function() _clock;

  /// Null once the PC saved the sign-in, else why it did not.
  Future<String?> send() async {
    final header = await cookies() ?? '';
    final session = cookieNamed(header, 'LEETCODE_SESSION');
    final csrf = cookieNamed(header, 'csrftoken');
    if (session == null || csrf == null) return 'Sign in to LeetCode first';
    try {
      // Cookies are not left in the database for a PC that is away.
      final beat = (await transport.heartbeat())?.beat;
      if (beat == null ||
          _clock().millisecondsSinceEpoch - beat >
              kOfflineAfter.inMilliseconds) {
        return 'The PC is offline';
      }
      return await _exchange({'session': session, 'csrf': csrf});
    } on CoachUnavailable catch (error) {
      return error.message;
    }
  }

  Future<String?> _exchange(Map<String, Object?> body) async {
    final rid = _ulid.next();
    final dev = await devices.deviceId();
    try {
      await transport.submit(rid, {'kind': 'signin', 'dev': dev, 'body': body});
      String? stale;
      for (var look = 0; look < tries; look++) {
        await pause(transport.resultPollEvery);
        final result = await transport.result(rid);
        if (result == null) continue;
        // A relay too old for this kind can share the database and answer
        // first; the current one then writes over it.
        if (result.error == 'unknown request kind') {
          stale = result.error;
          continue;
        }
        return result.ok ? null : result.error ?? 'The PC refused the sign-in';
      }
      return stale ?? 'No reply from the PC';
    } finally {
      await transport.forget(rid);
    }
  }
}
