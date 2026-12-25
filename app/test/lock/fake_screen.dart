/// An X server and a clock for the lock's tests.
library;

import 'dart:async';
import 'dart:ui';

import 'package:leetcode_guard/lock/lock_guard.dart';
import 'package:leetcode_guard/lock/vt_switch.dart';
import 'package:leetcode_guard/lock/x_screen.dart';

/// The big monitor.
const Monitor big = (
  name: 'DP-0',
  area: Rect.fromLTWH(0, 0, 3840, 2160),
  primary: true,
);

/// The one next to it.
const Monitor small = (
  name: 'HDMI-0',
  area: Rect.fromLTWH(3840, 0, 2560, 1440),
  primary: false,
);

/// Does what it is told and writes down what was asked.
class FakeScreen implements XScreen {
  /// What was asked, in order; looks at the monitors are left out.
  final asked = <String>[];

  /// The monitors; null when X does not say.
  List<Monitor>? on = [big];

  /// Whether the input is free.
  bool free = true;

  /// The password prompts on the screen.
  List<String> prompts = const [];

  /// Thrown by the call of this name.
  String? broken;

  /// Whether the window is on the screen.
  bool shown = false;

  void _ask(String what) {
    asked.add(what);
    if (what == broken) throw StateError(what);
  }

  @override
  List<Monitor>? monitors() {
    if (broken == 'monitors') throw StateError('monitors');
    return on;
  }

  @override
  void cover({required bool raise}) {
    _ask(raise ? 'cover' : 'cover below');
    shown = true;
  }

  @override
  void raise() => _ask('raise');

  @override
  bool grab() {
    _ask('grab');
    return free;
  }

  @override
  void ungrab() => _ask('ungrab');

  @override
  void focus() => _ask('focus');

  @override
  List<String> raisePrompts() {
    _ask('prompts');
    return prompts;
  }

  /// Where the study strip is.
  Rect? strip;

  @override
  void corner(Rect area) {
    _ask('corner');
    strip = area;
    shown = true;
  }

  @override
  void hide() {
    _ask('hide');
    shown = false;
  }
}

class _FakeTimer implements Timer {
  @override
  bool isActive = true;

  @override
  int tick = 0;

  @override
  void cancel() => isActive = false;
}

/// A guard over a [FakeScreen], with a clock that moves on request.
class GuardBench {
  /// A guard, [real] or for a demo; [onMonitors] gets the monitors too.
  new({
    bool real = true,
    void Function(List<Monitor>)? onMonitors,
    FakeScreen? over,
  }) : screen = over ?? FakeScreen() {
    guard = LockGuard(
      screen: screen,
      vt: VtSwitch(
        run: (program, args) async {
          screen.asked.add([program, ...args].join(' '));
          return 'options:       srvrkeys:none\n';
        },
        devices: () => 'keyboard',
      ),
      onMonitors: (seen) {
        drawn.add(seen);
        onMonitors?.call(seen);
      },
      onGrab: ({required held}) {
        if (deaf) throw StateError('claim');
        told.add(held);
      },
      real: real,
      uptime: () => now,
      repeat: (pause, body) {
        timers.add(_FakeTimer());
        _body = body;
        return timers.last;
      },
    );
  }

  /// The X server.
  final FakeScreen screen;

  /// The guard.
  late final LockGuard guard;

  /// The monitors it was told to draw on.
  final drawn = <List<Monitor>>[];

  /// What it said of the input.
  final told = <bool>[];

  /// Whether it cannot say it.
  bool deaf = false;

  /// The timers it started.
  final timers = <Timer>[];

  /// The clock.
  Duration now = Duration.zero;

  late void Function(Timer) _body;

  /// Lets [count] beats go by; a cancelled timer does nothing.
  void beats(int count) {
    for (var i = 0; i < count; i++) {
      now += beatPause;
      if (timers.last.isActive) _body(timers.last);
    }
  }

  /// What was asked since the last call.
  List<String> asked() {
    final all = [...screen.asked];
    screen.asked.clear();
    return all;
  }
}
