/// The lock screen's task for the browser: earn today's price with solves.
///
/// Its solves stay in memory: the visitor's ledger is never touched.
library;

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/site/lock_demo_shell.dart';
import 'package:leetcode_guard/site/rules.dart';
import 'package:leetcode_guard/src/ui/difficulty_mark.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the demo lock asking for [price] credits.
Future<void> showSolveLockDemo(BuildContext context, {required int price}) =>
    showLockDemo(
      context,
      builder: (_, unlock) => _SolveTask(price: price, onUnlock: unlock),
    );

class _SolveTask extends StatefulWidget {
  const new({required this.price, required this.onUnlock});

  final int price;
  final VoidCallback onUnlock;

  @override
  State<_SolveTask> createState() => _SolveTaskState();
}

class _SolveTaskState extends State<_SolveTask> {
  int _earned = 0;

  void _solve(String level) {
    setState(() => _earned += kWeights[level]!);
    if (_earned >= widget.price) widget.onUnlock();
  }

  @override
  Widget build(BuildContext context) {
    final paid = _earned >= widget.price;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.md,
        children: [
          const Icon(
            Icons.code,
            size: 48,
            semanticLabel: 'Solve problems to unlock this screen',
          ),
          Semantics(
            label: 'Credits earned of the price today',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: AppSpacing.sm,
              children: [
                const Icon(Icons.toll),
                Text(
                  '$_earned / ${widget.price}',
                  key: const Key('demo-credits'),
                  style: Theme.of(context).textTheme.displaySmall,
                ),
              ],
            ),
          ),
          LinearProgressIndicator(
            value: (_earned / widget.price).clamp(0, 1),
            semanticsLabel: 'Progress to unlock',
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              for (final level in kWeights.keys)
                Tooltip(
                  message: 'Accepted: $level',
                  child: OutlinedButton.icon(
                    key: Key('demo-$level'),
                    onPressed: paid ? null : () => _solve(level),
                    icon: const Icon(Icons.task_alt),
                    label: DifficultyMark(level),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
