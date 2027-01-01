/// The form that stands in for the harvest: the visitor types in a solve.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/site/rules.dart';
import 'package:leetcode_guard/src/ui/difficulty_mark.dart';
import 'package:material_ui/material_ui.dart';

/// The languages offered.
const kLangs = ['python3', 'typescript', 'javascript', 'java', 'cpp', 'go'];

/// Asks for one accepted solve; null when dismissed.
Future<({String title, String level, String lang})?> askSolve(
  BuildContext context,
) => showDialog(context: context, builder: (_) => const _LogDialog());

class _LogDialog extends StatefulWidget {
  const new();

  @override
  State<_LogDialog> createState() => _LogDialogState();
}

class _LogDialogState extends State<_LogDialog> {
  final _title = TextEditingController();
  String _level = 'Easy';
  String _lang = kLangs.first;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    Navigator.of(context)
        .pop((title: title.isEmpty ? '—' : title, level: _level, lang: _lang));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    icon: const Icon(Icons.task_alt, semanticLabel: 'Log an accepted solve'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        Semantics(
          label: 'Problem name',
          child: TextField(
            key: const Key('solve-title'),
            controller: _title,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.title)),
            onSubmitted: (_) => _save(),
          ),
        ),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            for (final level in kWeights.keys)
              ButtonSegment(
                value: level,
                // Four diamonds are wider than a third of a phone dialog.
                label: FittedBox(
                  child: DifficultyMark(
                    level,
                    // The picked segment is filled with the primary colour.
                    on: level == _level
                        ? Theme.of(context).colorScheme.onPrimary
                        : null,
                  ),
                ),
              ),
          ],
          selected: {_level},
          onSelectionChanged: (s) => setState(() => _level = s.first),
        ),
        AppMenuField<String>(
          initialValue: _lang,
          tooltip: 'Language',
          icon: const Icon(Icons.code),
          items: [
            for (final lang in kLangs)
              DropdownMenuItem(value: lang, child: Text(lang)),
          ],
          onChanged: (lang) => setState(() => _lang = lang ?? _lang),
        ),
      ],
    ),
    actionsAlignment: MainAxisAlignment.spaceEvenly,
    actions: [
      IconButton(
        tooltip: 'Cancel',
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.of(context).pop(),
      ),
      IconButton.filled(
        key: const Key('solve-save'),
        tooltip: 'Save',
        icon: const Icon(Icons.check),
        onPressed: _save,
      ),
    ],
  );
}
