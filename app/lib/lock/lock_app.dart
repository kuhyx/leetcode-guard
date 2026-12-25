/// Draws the lock's window: every monitor at its own place, or the study strip.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/lock_view.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:leetcode_guard/lock/strip_view.dart';
import 'package:leetcode_guard/lock/x_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The one window, which reaches over all monitors.
class LockApp extends StatelessWidget {
  /// Shows [window].
  const new({required this.window, super.key});

  /// What to show.
  final LockWindow window;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    color: Colors.black,
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Arial',
      colorScheme: const ColorScheme.dark(
        primary: AppPalette.accent,
        onPrimary: AppPalette.onFill,
        surface: AppPalette.ink,
        error: AppPalette.danger,
      ),
    ),
    home: MediaQuery.withNoTextScaling(
      child: Material(
        color: Colors.black,
        child: ListenableBuilder(
          listenable: window,
          builder: (context, _) => _content(context),
        ),
      ),
    ),
  );

  Widget _content(BuildContext context) {
    final strip = window.stripText;
    if (strip != null) {
      final height = window.main?.area.height ?? 0;
      return StripView(
        text: strip,
        theme: LockTheme(height),
        hooks: window.hooks,
      );
    }
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return Stack(
      children: [
        for (final monitor in window.monitors)
          Positioned.fromRect(
            key: ValueKey(monitor.name),
            rect: _logical(monitor, ratio),
            // Its own overlay: a word about a button stays on its monitor.
            child: Overlay.wrap(
              child: ListenableBuilder(
                listenable: window,
                builder: (context, _) => LockView(
                  window: window,
                  theme: LockTheme(monitor.area.height),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// X counts in pixels, Flutter in its own unit.
  static Rect _logical(Monitor monitor, double ratio) => Rect.fromLTRB(
    monitor.area.left / ratio,
    monitor.area.top / ratio,
    monitor.area.right / ratio,
    monitor.area.bottom / ratio,
  );
}
