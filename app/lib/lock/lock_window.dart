/// The lock's window, as the rules see it: what it shows now, and whether it
/// is over the whole screen, a small strip in a corner, or gone.
library;

import 'dart:async';
import 'dart:ui' show Rect;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:leetcode_guard/guard/breakglass.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/lock/lock_guard.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/strip_dots.dart';
import 'package:leetcode_guard/lock/way_out.dart';
import 'package:leetcode_guard/lock/x_screen.dart';

/// How wide the study strip is.
const stripWidth = 320;

/// What a press on the window does.
class WindowHooks {
  /// Without an argument its button is not there.
  const new({
    this.view = const ViewHooks(),
    this.onBack,
    this.onTab,
    this.onClose,
    this.onEndEvening,
    this.stop = stopCommand,
  });

  /// The list, the tutor and the way out.
  final ViewHooks view;

  /// Back to the lock, on the study strip.
  final VoidCallback? onBack;

  /// To the extra tab and back, on the study strip.
  final VoidCallback? onTab;

  /// Closes a demo.
  final VoidCallback? onClose;

  /// Ends the evening.
  final VoidCallback? onEndEvening;

  /// The command that always works.
  final String stop;
}

/// How tall the strip is for [text], and its line heights are fixed so that
/// this is always right.
double stripHeight(StripText text, LockTheme theme) {
  final grid = dotGrid(text.filled, text.hollow, width: stripWidth);
  final dots = grid.spots.isEmpty ? checkHeight : grid.height.toDouble();
  final verdict = text.headline.isEmpty ? 0.0 : theme.stripLine;
  return theme.sm +
      theme.stripLine +
      verdict +
      theme.xs +
      dots +
      theme.xs +
      AppButtonSize.touch +
      theme.sm;
}

/// The one window of the lock.
class LockWindow extends ChangeNotifier implements LockScreen {
  /// [guard] makes the hold on the screen; [onClosed] runs once everything is
  /// given back.
  new({
    required this.screen,
    required LockGuard Function(void Function(List<Monitor> monitors)) guard,
    this.onClosed,
    this.now = DateTime.now,
  }) {
    this.guard = guard(_onMonitors);
  }

  /// The X server.
  final XScreen screen;

  /// The hold on the screen.
  late final LockGuard guard;

  /// Runs after the screen is let go of.
  final void Function()? onClosed;

  /// The clock.
  final DateTime Function() now;

  /// What the buttons do. Set once the lock behind them is there.
  WindowHooks get hooks => _hooks;
  WindowHooks _hooks = const WindowHooks();
  set hooks(WindowHooks value) {
    _hooks = value;
    notifyListeners();
  }

  /// What to show; null before the first [paint].
  ViewModel? get model => _model;
  ViewModel? _model;

  /// The mark of a failure since the last [paint]; null without one.
  String? get warning => _warning;
  String? _warning;

  /// The monitors to draw on.
  List<Monitor> get monitors => _monitors;
  List<Monitor> _monitors = const [];

  /// What the strip shows; null while the whole lock is up.
  StripText? get stripText => _strip;
  StripText? _strip;

  /// The open form.
  WayOut? get form => _form;
  WayOut? _form;

  final Completer<void> _closed = Completer();

  /// Done when the screen, the consoles and the turn are given back.
  Future<void> get closed => _closed.future;

  void _onMonitors(List<Monitor> seen) {
    _monitors = seen;
    notifyListeners();
  }

  /// The monitor the strip is on: where he is looking.
  Monitor? get main => _monitors.isEmpty
      ? null
      : _monitors.firstWhere(
          (one) => one.primary,
          orElse: () => _monitors.first,
        );

  @override
  Future<bool> suspend({required bool held}) => guard.suspend(held: held);

  @override
  Future<bool> resume() {
    _strip = null;
    notifyListeners();
    return guard.arm();
  }

  @override
  void paint(ViewModel model) {
    _model = model;
    _warning = null;
    notifyListeners();
  }

  @override
  void warn(String mark) {
    _warning = mark;
    notifyListeners();
  }

  /// Called again every second: a window that covers the strip loses it.
  @override
  void strip(StripText? text) {
    // The lock is over the whole screen, or gone: no strip belongs there.
    if (guard.armed || _closing) return;
    if (text == null) {
      if (_strip == null) return;
      screen.hide();
      _strip = null;
      return notifyListeners();
    }
    _monitors = screen.monitors() ?? _monitors;
    final on = main;
    if (on == null) return;
    final theme = LockTheme(on.area.height);
    screen.corner(
      Rect.fromLTWH(
        on.area.right - stripWidth - theme.md,
        on.area.top + theme.md,
        stripWidth.toDouble(),
        stripHeight(text, theme),
      ),
    );
    _strip = text;
    notifyListeners();
  }

  @override
  bool get formOpen => _form != null;

  @override
  void openForm(EscapeTracker tracker, void Function(String reason) granted) {
    if (_form != null) return;
    _form = WayOut(tracker, (reason) {
      _closeForm();
      granted(reason);
    }, now: now);
    notifyListeners();
  }

  void _closeForm() {
    final gone = _form;
    _form = null;
    notifyListeners();
    // The fields on the screen still hold its text until the next frame.
    if (gone != null) unawaited(Future(gone.dispose));
  }

  bool _closing = false;

  @override
  void close() {
    if (_closing) return;
    _closing = true;
    unawaited(_letGo());
  }

  Future<void> _letGo() async {
    try {
      await guard.close();
      onClosed?.call();
    } on Object catch (error, trace) {
      guardLog('the window closed with a failure: $error\n$trace');
    } finally {
      _closed.complete();
    }
  }
}
