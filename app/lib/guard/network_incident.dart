/// What the lock does when LeetCode cannot be reached
/// (`_network_incident.py`).
///
/// The history of incidents is an `EscapeTracker` with [incidentEscape]; its
/// answers come in as functions.
library;

import 'dart:math';

import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/glyphs.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/netcheck.dart';

/// Weekly, monthly and quarterly budget: effectively unlimited, so a long ISP
/// outage cannot brick the machine.
const incidentBudget = 99;

/// The first wait; the tracker doubles it per recent incident.
const incidentLockoutSeconds = 300;

/// Where the doubling stops, before it outruns real outages.
const incidentLockoutCapSeconds = 1800;

/// How long the written account must be.
const justificationMinChars = 120;

/// How many old accounts the form shows again.
const historyReviewCount = 10;

/// The way out for a day this machine is offline.
const incidentEscape = EscapePolicy(
  name: 'network-incident',
  perWeek: incidentBudget,
  perMonth: incidentBudget,
  perQuarter: incidentBudget,
  lockoutSeconds: incidentLockoutSeconds,
);

/// What a diagnosis means for the lock right now.
class IncidentPolicy {
  /// A decision with the text for the lock surface.
  const new(
    this.message, {
    this.unlockNow = false,
    this.requireForm = false,
    this.waitSeconds = 0,
  });

  /// Shown verbatim on the lock surface.
  final String message;

  /// Release at once; only ever a remote outage.
  final bool unlockNow;

  /// Hold until a written account is accepted.
  final bool requireForm;

  /// How long the form stays disabled.
  final int waitSeconds;
}

/// Turns [diagnosis] into what the lock should do.
///
/// [lockoutSeconds] is the tracker's escalating wait, asked only when this
/// machine is at fault.
IncidentPolicy decidePolicy(
  NetworkDiagnosis diagnosis, {
  required int Function() lockoutSeconds,
}) {
  switch (diagnosis.verdict) {
    case NetworkVerdict.remoteOutage:
      guardLog(
        'unlocking because LeetCode is unreachable while this machine is '
        'online: ${diagnosis.reason}',
      );
      return const IncidentPolicy(
        '${Glyph.siteDown}  ${Glyph.solved}',
        unlockNow: true,
      );
    case NetworkVerdict.online:
      return const IncidentPolicy(Glyph.siteUp);
    case NetworkVerdict.localOffline || NetworkVerdict.localTampered:
      final wait = min(lockoutSeconds(), incidentLockoutCapSeconds);
      final minutes = max(1, wait ~/ 60);
      guardLog('this machine looks offline: ${diagnosis.reason}');
      return IncidentPolicy(
        '${Glyph.offline}  ${Glyph.notStarted} $minutes${Glyph.minutes}  '
        '${Glyph.escape}',
        requireForm: true,
        waitSeconds: wait,
      );
  }
}

/// Validates and stores one incident; a complaint for the user, or null when it
/// was accepted.
String? recordIncident({
  required String reason,
  required NetworkDiagnosis diagnosis,
  required String? Function() validate,
  required bool Function() record,
}) {
  final complaint = validate();
  if (complaint != null) return complaint;
  if (!record()) {
    guardLog('failed to record a network incident');
    return 'Could not record the incident -- try again.';
  }
  guardLog('network incident recorded (${diagnosis.verdict.word}): $reason');
  return null;
}
