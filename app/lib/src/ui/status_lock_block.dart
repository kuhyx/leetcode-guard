/// The PC lock on the phone: while today is unpaid, the Status tab opens on
/// the lock window's own card, drawn by the same widgets from the screen the
/// PC sends. The one difference: nothing here holds the phone, so there is no
/// way out to offer and no break-glass lines.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/guard/view_types.dart';
import 'package:leetcode_guard/lock/lock_card.dart';
import 'package:leetcode_guard/lock/lock_theme.dart';
import 'package:leetcode_guard/src/data/external_launch.dart';
import 'package:leetcode_guard/src/data/prefs_step_ticks.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';
import 'package:leetcode_guard/src/problem_url.dart';
import 'package:leetcode_guard/src/ui/status_suggestions.dart' show UrlOpener;
import 'package:material_ui/material_ui.dart';

/// The most of the window the card may take; past it the card scrolls, so the
/// phone's sections below keep their room.
const kLockMaxHeightShare = 0.55;

/// The lock's card on the phone.
class StatusLockBlock extends StatefulWidget {
  /// Creates the card over [lock]; [openUrl] opens every link.
  const new({required this.lock, required this.openUrl, super.key});

  /// The lock section on screen.
  final LockData lock;

  /// Hands a link to the OS.
  final UrlOpener openUrl;

  /// The card for [s], or none while today is paid, unknown or the snapshot
  /// has no screen.
  static List<Widget> header(StatusData? s, UrlOpener openUrl) => [
    if (s?.lock case final LockData lock
        when (lock.unpaid ?? false) && lock.view != null)
      StatusLockBlock(lock: lock, openUrl: openUrl),
  ];

  @override
  State<StatusLockBlock> createState() => _StatusLockBlockState();
}

class _StatusLockBlockState extends State<StatusLockBlock> {
  final _refused = <String>{};

  /// Null until read: the steps buttons come a frame later.
  PrefsStepTicks? _ticks;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTicks());
  }

  Future<void> _loadTicks() async {
    final ticks = await PrefsStepTicks.load();
    if (mounted) setState(() => _ticks = ticks);
  }

  /// A problem's page, or the tutor at a route; anything else is not followed.
  Future<void> _open(String link) async {
    final url = link.startsWith('/')
        ? tutorUri(link)
        : isProblemUrl(link)
        ? Uri.parse(link)
        : null;
    if (url != null && await widget.openUrl(url)) return;
    if (mounted) setState(() => _refused.add(link));
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.lock.view!;
    final size = MediaQuery.sizeOf(context);
    final theme = LockTheme(size.height);
    final rework = model.screen.rework;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: size.height * kLockMaxHeightShare),
      // Dark as the PC lock is, whatever the phone is set to.
      child: Theme(
        data: buildDarkTheme(),
        child: AppCard(
          padding: EdgeInsets.zero,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(theme.md),
            child: LockCard(
              model: model,
              theme: theme,
              refused: _refused,
              hooks: ViewHooks(
                onOpen: _open,
                onLearn: _open,
                ticks: _ticks,
                onRework: rework == null
                    ? null
                    : (slug) => _open(reworkRoute(rework, slug)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
