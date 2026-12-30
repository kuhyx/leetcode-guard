/// The browser version: the real status and profile cards over the
/// visitor's own ledger. The Coach and post-mortem tabs need the PC.
///
/// Like the app, it paints no words (textgate): icons carry spoken names.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:leetcode_guard/site/log_solve.dart';
import 'package:leetcode_guard/site/rules.dart';
import 'package:leetcode_guard/site/solve_lock_demo.dart';
import 'package:leetcode_guard/site/store.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:leetcode_guard/src/ui/card_grid.dart';
import 'package:leetcode_guard/src/ui/difficulty_mark.dart';
import 'package:leetcode_guard/src/ui/profile_tab.dart';
import 'package:leetcode_guard/src/ui/projection_section.dart';
import 'package:leetcode_guard/src/ui/status_days.dart';
import 'package:leetcode_guard/src/ui/status_glyphs.dart';
import 'package:leetcode_guard/src/ui/status_sections.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The app root.
class SiteGuardApp extends StatelessWidget {
  /// Runs on [store] through [controller].
  const new({required this.store, required this.controller, super.key});

  /// The visitor's ledger.
  final SiteStore store;

  /// The real app's controller, fed by [store].
  final StatusController controller;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'LeetGuard',
    debugShowCheckedModeBanner: false,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    home: _Shell(store, controller),
  );
}

class _Shell extends StatefulWidget {
  const new(this.store, this.controller);

  final SiteStore store;
  final StatusController controller;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int _tab = 0;

  SiteStore get _store => widget.store;
  StatusController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c
      ..addListener(_changed)
      ..start();
  }

  @override
  void dispose() {
    _c
      ..removeListener(_changed)
      ..stop();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _log() async {
    final solve = await askSolve(context);
    if (solve == null) return;
    await _store.log(title: solve.title, level: solve.level, lang: solve.lang);
    await _c.refresh();
  }

  Future<void> _replace(
    Future<void> Function() change, {
    required String spoken,
  }) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.delete_forever, size: 48, semanticLabel: spoken),
        // How many logged solves the tick throws away.
        content: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.code),
            const SizedBox(width: AppSpacing.sm),
            Text('${_store.ledger.solves.length}'),
          ],
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          Tooltip(
            message: 'Cancel',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Icon(Icons.close, semanticLabel: 'Cancel'),
            ),
          ),
          Tooltip(
            message: 'Replace',
            child: FilledButton(
              style: AppButton.filled(AppButtonTone.danger),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Icon(Icons.check, semanticLabel: 'Replace'),
            ),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await change();
    await _c.refresh();
  }

  Widget _todayLog() {
    final today = dayKey(_store.today);
    final solves = _store.ledger.solves.where((s) => s.day == today).toList();
    return SectionCard(
      spoken: 'Logged today',
      leading: sectionIcon(Icons.edit_note, spoken: 'Logged today'),
      children: [
        if (solves.isEmpty)
          const Icon(Icons.inbox_outlined, semanticLabel: 'Nothing logged yet'),
        for (final solve in solves.reversed)
          Row(
            children: [
              DifficultyMark(solve.level),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(solve.title)),
              IconButton(
                tooltip: 'Remove ${solve.title}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await _store.remove(solve);
                  await _c.refresh();
                },
              ),
            ],
          ),
      ],
    );
  }

  Widget _status() {
    final snap = _c.snapshot;
    final s = snap?.status;
    return CardGrid(
      listKey: const Key('status-list'),
      cards: [
        verdictSection(context, s),
        _todayLog(),
        creditsSection(context, s),
        ProjectionSection(
          progress: snap?.progress,
          projections: snap?.projections,
          price: snap?.projectionPrice,
          totalsKnown: false,
        ),
        solvesSection(context, s),
        daysSection(s),
      ],
      // Room to scroll the last card clear of the button.
      footer: const [SizedBox(height: 72)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: AppBar(
        leading: const Padding(padding: EdgeInsets.all(8), child: KLogoSmall()),
        actions: [
          IconButton(
            tooltip: 'Lock',
            icon: const Icon(Icons.lock, semanticLabel: 'Lock demo'),
            onPressed: () => unawaited(
              showSolveLockDemo(
                context,
                price: _store.ledger.cost(_store.today),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Data',
            onSelected: (choice) => unawaited(
              choice == 'empty'
                  ? _replace(
                      _store.startEmpty,
                      spoken: 'Start an empty ledger?',
                    )
                  : _replace(
                      _store.loadSample,
                      spoken: 'Load the sample month?',
                    ),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'empty',
                child: Icon(Icons.delete_sweep, semanticLabel: 'Start empty'),
              ),
              PopupMenuItem(
                value: 'sample',
                child: Icon(Icons.auto_awesome, semanticLabel: 'Sample month'),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: KuhyCredit(size: 32, below: true),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: contentMaxWidth(gridColumns(width)),
          ),
          child: _tab == 0
              ? _status()
              : ProfileTab(
                  profile: _c.snapshot?.profile,
                  today: _store.today,
                  now: _c.now(),
                  totalsKnown: false,
                ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('log-solve'),
        tooltip: 'Log',
        onPressed: _log,
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.lock_clock), label: 'Status'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}
