/// Every test runs in Polish time, whatever zone the computer is set to.
///
/// The golden answers were written in UTC and in Europe/Warsaw, and a rule such
/// as "the night lockdown locked after noon" reads the local clock: in New York
/// or Tokyo right code failed its tests (2027-01-02). Dart cannot set its zone,
/// the C library can. Programs that a test starts get it too.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';

@Native<Int Function(Pointer<Uint8>, Pointer<Uint8>, Int)>(
  symbol: 'setenv',
  isLeaf: true,
)
external int _setenv(Pointer<Uint8> name, Pointer<Uint8> value, int overwrite);

@Native<Void Function()>(symbol: 'tzset', isLeaf: true)
external void _tzset();

/// Called by `flutter test` around the tests of each file.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final name = utf8.encode('TZ\x00');
  final zone = utf8.encode('Europe/Warsaw\x00');
  _setenv(name.address, zone.address, 1);
  _tzset();
  await testMain();
}
