/// The whole lock on one monitor.
library;

import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:leetcode_guard/guard/breakglass.dart';
import 'package:leetcode_guard/guard/view_model.dart';
import 'package:leetcode_guard/lock/escape_form.dart';
import 'package:leetcode_guard/lock/lock_card.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/lock_window.dart';
import 'package:material_ui/material_ui.dart';

/// How wide the column in the middle is.
const columnWidth = 900.0;

/// How far the buttons in the corners are from the edges.
const _corner = 10.0;

/// One monitor. Everything on it is made smaller when it does not fit, so that
/// the way out is never cut off.
class LockView extends StatelessWidget {
  /// Shows what [window] says.
  const new({required this.window, required this.theme, super.key});

  /// What to show, and what the buttons do.
  final LockWindow window;

  /// The sizes.
  final LockTheme theme;

  @override
  Widget build(BuildContext context) {
    final model = window.model;
    final form = window.form;
    final hooks = window.hooks;
    return ColoredBox(
      color: lockColors.surface,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(theme.md),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  spacing: theme.xl,
                  children: [
                    SizedBox(
                      width: columnWidth,
                      child: _Column(
                        window: window,
                        model: model,
                        theme: theme,
                      ),
                    ),
                    // Beside the lock, not over it: a form opened by mistake
                    // does not stand before the problems.
                    if (form != null)
                      EscapeForm(
                        key: ObjectKey(form),
                        form: form,
                        theme: theme,
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (hooks.onClose case final close?)
            Positioned(
              left: _corner,
              top: _corner,
              child: GlyphButton(
                icon: Icons.close,
                tip: 'close',
                tone: AppButtonTone.danger,
                onPressed: close,
              ),
            ),
          if (hooks.onEndEvening case final end?)
            Positioned(
              right: _corner,
              top: _corner,
              child: GlyphButton(
                icon: Icons.nightlight,
                tip: 'end',
                onPressed: end,
              ),
            ),
          Positioned(
            right: theme.xl,
            bottom: theme.xl,
            child: const KuhyCredit(size: 44),
          ),
        ],
      ),
    );
  }
}

class _Column extends StatelessWidget {
  const new({required this.window, required this.model, required this.theme});

  final LockWindow window;
  final ViewModel? model;
  final LockTheme theme;

  Widget _text(String text, TextStyle style) =>
      Text(text, style: style, textAlign: TextAlign.center);

  Widget _state(ViewModel model) {
    final warning = window.warning;
    final watching = warning == null && model.statusOk;
    return LockCard(
      model: model,
      theme: theme,
      hooks: window.hooks.view,
      status: _text(
        warning ?? model.statusLine,
        theme.body(watching ? lockColors.onSurfaceVariant : lockStatus.danger),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final escape = window.hooks.view.onEscape;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: theme.md,
      children: [
        ?switch (model) {
          final model? => _state(model),
          null => null,
        },
        // Always here, whatever is wrong with the rest.
        _text(
          breakglassLines(
            consoleOff: window.guard.real,
            stop: window.hooks.stop,
          ).join('\n'),
          theme.caption(lockColors.onSurfaceVariant),
        ),
        if (escape != null && (model?.showEscape ?? false))
          GlyphButton(
            icon: Icons.logout,
            tip: 'escape',
            tone: AppButtonTone.danger,
            onPressed: escape,
          ),
      ],
    );
  }
}
