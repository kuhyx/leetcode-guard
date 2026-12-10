import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/format.dart';
import 'package:material_ui/material_ui.dart';

import '../support/coach_rig.dart';

void main() {
  testWidgets('Claude out: the refusal shows when it is back', (tester) async {
    final rig = await pumpCoach(tester);
    await startMissingNumber(tester, rig);
    final back = DateTime(2026, 12, 10, 18, 5);
    rig.transport.relay.claudeOutUntil = back.millisecondsSinceEpoch;
    await tapKey(tester, 'hint');
    await settle(tester, rig);
    expect(find.byIcon(Icons.smart_toy), findsOneWidget);
    expect(find.text(asOf(back)), findsOneWidget);
  });
}
