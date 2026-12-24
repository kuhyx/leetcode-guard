import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/hold/screen_hold.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  void answer(Future<Object?>? Function(MethodCall call)? handler) =>
      messenger.setMockMethodCallHandler(kHoldChannel, handler);
  tearDown(() => answer(null));

  test('it passes on what Android says', () async {
    final asked = <String>[];
    answer((call) async {
      asked.add(call.method);
      return call.method == 'hold';
    });
    expect(await const ScreenHold().hold(), isTrue);
    expect(await const ScreenHold().release(), isFalse);
    expect(asked, ['hold', 'release']);
  });

  test('no reply, an error or no Android at all is not a hold', () async {
    answer((_) async => null);
    expect(await const ScreenHold().hold(), isFalse);
    answer((_) async => throw PlatformException(code: 'x'));
    expect(await const ScreenHold().hold(), isFalse);
    answer(null);
    expect(await const ScreenHold().hold(), isFalse);
  });
}
