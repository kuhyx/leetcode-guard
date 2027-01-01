/// The tray icon that i3 starts. Only wiring: see `lib/guard/tray.dart`.
library;

import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/tray.dart';
import 'package:tray_icon/tray_icon.dart';

Future<void> main() async {
  final tray = Tray(Platform.environment['HOME']!);
  final icon = await TrayIcon.start(trayName, await tray.look());
  Future<void> refresh() async => icon.show(await tray.look());
  final timer = Timer.periodic(
    const Duration(minutes: 1),
    (_) => unawaited(refresh()),
  );
  icon
    ..clicks.listen((_) => unawaited(tray.open()))
    ..picks.listen(
      (id) => unawaited(id == 'quit' ? icon.close() : refresh()),
      onError: (Object error) => guardLog('$error'),
    );
  await icon.done;
  timer.cancel();
}
