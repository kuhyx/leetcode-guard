/// The diagnostic sections of the Status tab: integrity and environment.
/// The suggested problems live in `status_suggestions.dart`.
///
/// Icons, marks and numbers only (textgate): Python's notes are spoken and
/// drawn as their own dates and numbers.
library;

import 'package:leetcode_guard/src/format.dart';
import 'package:leetcode_guard/src/model/snapshot.dart';
import 'package:leetcode_guard/src/ui/more_sheet.dart';
import 'package:leetcode_guard/src/ui/status_glyphs.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

export 'package:leetcode_guard/src/ui/status_suggestions.dart';

/// "Ledger integrity": HMAC verification counts.
Widget integritySection(BuildContext context, StatusData? s) {
  const semantics = 'Ledger integrity';
  final leading = sectionIcon(Icons.verified_user_outlined, spoken: semantics);
  final i = s?.integrity;
  if (i == null) {
    return SectionCard.unknown(spoken: semantics, leading: leading);
  }
  final danger = Theme.of(context).colorScheme.error;
  return SectionCard(
    spoken: semantics,
    leading: leading,
    children: [
      ...iconPairs([
        InfoRow(
          show(i.ok),
          spoken: i.ok == false
              ? 'HMAC checking OFF (key unreadable)'
              : 'HMAC checking',
          icon: i.ok == false ? Icons.key_off : Icons.key,
          color: i.ok == false ? danger : null,
          key: const Key('row-HMAC checking'),
        ),
        InfoRow(
          show(i.tampered),
          spoken: 'Tampered',
          icon: Icons.gpp_bad_outlined,
          color: (i.tampered ?? 0) > 0 ? danger : null,
        ),
        InfoRow(
          show(i.discounted),
          spoken: 'Discounted',
          icon: Icons.remove_circle_outline,
        ),
        InfoRow(
          show(i.unparsable),
          spoken: 'Unparsable',
          icon: Icons.broken_image,
        ),
        InfoRow(
          show(i.totalEntries),
          spoken: 'Ledger entries',
          icon: Icons.list_alt,
        ),
        InfoRow(show(i.bootstrapped), spoken: 'Seeded', icon: Icons.grass),
        InfoRow(
          show(i.clockTrusted),
          spoken: 'Clock trusted',
          icon: Icons.schedule,
        ),
      ]),
      // The ledger's path on the PC: data, kept as written.
      if (i.ledgerPath case final String path) Muted(path),
    ],
  );
}

/// The icon of each problem-pool source (`PoolSource` in
/// `pool_resolve.dart`), and whether it is a warning.
(IconData, bool) poolSourceIcon(String? source) => switch (source) {
  final String s when s.startsWith('live') => (
    Icons.cloud_done_outlined,
    false,
  ),
  final String s when s.startsWith('stale-cache') => (Icons.history, true),
  final String s when s.startsWith('cache') => (Icons.save_outlined, false),
  'none' => (Icons.cloud_off, true),
  _ => (Icons.help_outline, false),
};

/// "Environment": clock trust, LeetCode auth and where suggestions came from.
Widget environmentSection(BuildContext context, StatusData? s) {
  const semantics = 'Environment';
  final leading = sectionIcon(
    Icons.settings_suggest_outlined,
    spoken: semantics,
  );
  final e = s?.environment;
  if (e == null) {
    return SectionCard.unknown(spoken: semantics, leading: leading);
  }
  final warning = statusColors(context).warning;
  final (poolIcon, poolWarn) = poolSourceIcon(e.poolSource);
  final nextFire = e.timer?.nextFire;
  return SectionCard(
    spoken: semantics,
    leading: leading,
    children: [
      ...iconPairs([
        InfoRow(
          show(e.clockTrusted),
          spoken: 'Clock trusted',
          icon: Icons.schedule,
          color: e.clockTrusted == false ? warning : null,
        ),
        InfoRow(
          show(e.authPresent),
          spoken: 'LeetCode cookies loaded',
          icon: Icons.cookie_outlined,
          color: e.authPresent == false ? warning : null,
        ),
        InfoRow(
          e.poolSource == null ? kUnknown : factsOf(e.poolSource!),
          spoken: 'Suggestions from ${show(e.poolSource)}',
          icon: poolIcon,
          color: poolWarn ? warning : null,
          key: const Key('row-Suggestions from'),
        ),
        InfoRow(
          show(e.timer?.enabled),
          spoken: 'Timer enabled',
          icon: Icons.timer,
        ),
      ]),
      // systemd's "Sat 2026-10-24 09:00:00 CEST": the date and time only.
      InfoRow(
        nextFire == null ? kUnknown : factsOf(nextFire),
        spoken: 'Next fire ${show(nextFire)}',
        icon: Icons.alarm,
        key: const Key('row-Next fire'),
      ),
      showAllButton(
        context,
        label: '',
        icon: Icons.info_outline,
        spoken: semantics,
        rows: [
          if (e.authNote case final String note)
            spokenNote(Icons.cookie_outlined, note),
          ...iconPairs([
            InfoRow(
              show(e.cookiesConfigured),
              spoken: 'Cookies configured',
              icon: Icons.cookie_outlined,
            ),
            InfoRow(
              show(e.syncConfigured),
              spoken: 'Sync token configured',
              icon: Icons.sync,
            ),
          ]),
          spokenNote(Icons.timer, e.timer?.detail, unknownSemantics: 'Timer'),
          spokenNote(
            Icons.inventory_2_outlined,
            e.poolCacheSummary,
            unknownSemantics: 'Problem pool:',
          ),
          spokenNote(
            Icons.offline_pin_outlined,
            e.statementCacheSummary,
            unknownSemantics: 'Offline statements:',
          ),
          for (final note in e.poolNotes ?? const <String>[])
            spokenNote(Icons.notes, note),
        ],
      ),
    ],
  );
}
