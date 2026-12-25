/// Draws the form of a way out over the lock (`_escape_form.py`).
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/lock/way_out.dart';
import 'package:material_ui/material_ui.dart';

/// The card with the three fields.
class EscapeForm extends StatelessWidget {
  /// Of [form].
  const new({required this.form, required this.theme, super.key});

  /// What is typed, and what submit does.
  final WayOut form;

  /// The sizes.
  final LockTheme theme;

  Widget _field(WayOutField field, String sign, {int lines = 1}) {
    final refused = form.refused == field;
    // one-look: the look of gatelock/_theme.py; a low screen gets it smaller
    final line = OutlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: refused
          ? const BorderSide(color: AppPalette.danger, width: 2)
          : const BorderSide(color: AppPalette.lineDark),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: theme.sm,
      children: [
        SizedBox(
          width: theme.xl,
          child: Text(sign, style: theme.title(AppPalette.mutedOnDark)),
        ),
        Expanded(
          child: TextField(
            controller: form.typed[field],
            autofocus: field == WayOutField.reason,
            minLines: lines,
            maxLines: lines,
            style: theme.body(AppPalette.textOnDark),
            cursorColor: AppPalette.accent,
            decoration: InputDecoration(
              isDense: true, // one-look: lock window
              filled: true, // one-look: lock window
              fillColor: AppPalette.ink, // one-look: lock window
              enabledBorder: line, // one-look: lock window
              focusedBorder:
                  refused // one-look: lock window
                  ? line
                  : line.copyWith(
                      borderSide: const BorderSide(color: AppPalette.accent),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([form, form.typed[WayOutField.description]]),
    builder: (context, _) => Container(
      width: 760,
      padding: EdgeInsets.all(theme.md),
      color: AppPalette.inkRaised1,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: theme.sm,
        children: [
          Text(form.budget, style: theme.title(AppPalette.danger)),
          _field(WayOutField.reason, '✎'),
          _field(WayOutField.onset, '◷'),
          _field(WayOutField.description, '¶', lines: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${form.written}/${EscapePolicy.reasonLength}',
              style: theme.caption(
                form.enough ? AppPalette.success : AppPalette.danger,
              ),
            ),
          ),
          if (form.recent.isNotEmpty)
            Text(form.recent, style: theme.caption(AppPalette.mutedOnDark)),
          if (form.failed)
            Text(Glyph.blind, style: theme.title(AppPalette.danger)),
          GlyphButton(
            glyph: Glyph.submit,
            tip: 'submit',
            style: theme.title(AppPalette.onFill),
            fill: AppPalette.warning,
            onPressed: form.submit,
          ),
        ],
      ),
    ),
  );
}
