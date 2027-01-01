/// Draws the form of a way out over the lock.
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: theme.sm,
      children: [
        SizedBox(
          width: theme.xl,
          child: Text(sign, style: theme.title(lockColors.onSurfaceVariant)),
        ),
        Expanded(
          child: TextField(
            controller: form.typed[field],
            autofocus: field == WayOutField.reason,
            minLines: lines,
            maxLines: lines,
            style: theme.body(lockColors.onSurface),
            cursorColor: lockColors.primary,
            // The theme draws the field; an empty error line turns a refused
            // one red.
            decoration: InputDecoration(errorText: refused ? '' : null),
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
      color: lockColors.surfaceContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: theme.sm,
        children: [
          Text(form.budget, style: theme.title(lockStatus.danger)),
          _field(WayOutField.reason, '✎'),
          _field(WayOutField.onset, '◷'),
          _field(WayOutField.description, '¶', lines: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${form.written}/${EscapePolicy.reasonLength}',
              style: theme.caption(
                form.enough ? lockStatus.success : lockStatus.danger,
              ),
            ),
          ),
          if (form.recent.isNotEmpty)
            Text(
              form.recent,
              style: theme.caption(lockColors.onSurfaceVariant),
            ),
          if (form.failed)
            Text(Glyph.blind, style: theme.title(lockStatus.danger)),
          GlyphButton(
            icon: Icons.check,
            tip: 'submit',
            tone: AppButtonTone.warning,
            onPressed: form.submit,
          ),
        ],
      ),
    ),
  );
}
