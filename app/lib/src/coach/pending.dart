/// A request in flight, and a request the relay answered with an error.
library;

import 'package:leetcode_guard/src/format.dart';
import 'package:leetcode_guard/src/model/coach_relay.dart';
import 'package:leetcode_guard/src/model/json_read.dart';

/// Where an in-flight request stands.
enum RequestPhase {
  /// Sent; the relay has not started it.
  queued,

  /// `heartbeat.busy` names it: the coach is on it.
  working,

  /// No result after 300 s: offer "send again" (the same rid).
  stalled,

  /// The send itself failed: offer "retry" (the same rid).
  notSent,

  /// The PC cannot answer and the phone is on it: not resent, not polled.
  phone,
}

/// One request with its identity fixed: every resend reuses [rid], so the
/// relay's done-map re-answers a finished one instead of running it twice.
class PendingRequest {
  /// Creates the request, first sent at [sentAt].
  new(
    this.rid,
    this.kind,
    this.body, {
    required this.sentAt,
    this.said = false,
  });

  /// The ULID.
  final String rid;

  /// One of the seven kinds.
  final String kind;

  /// The kind's body.
  final Json body;

  /// When it was last (re)sent; the 300 s stall counts from here.
  DateTime sentAt;

  /// Where it stands.
  RequestPhase phase = RequestPhase.queued;

  /// Why the last send failed ([RequestPhase.notSent]).
  String? error;

  /// A PUT of it may have reached the database, so the PC may run it: the
  /// phone takes it back first.
  bool mayBeThere = false;

  /// The phone may hold its claim; the next PUT replaces the whole node.
  bool claim = false;

  /// The phone was asked once; it is never asked again.
  bool asked = false;

  /// A send or a take-back is running: nothing else moves it now.
  bool moving = false;

  /// Why the phone had no answer; shown while it waits for the PC.
  String? note;

  /// The PC already has kuhy's line (it ran and could not answer). Such a
  /// request is never written to the outbox.
  final bool said;

  /// The banner's words.
  String get text =>
      note ??
      switch (phase) {
        RequestPhase.queued => 'Queued on the PC...',
        RequestPhase.working => 'The coach is working...',
        RequestPhase.stalled => 'No reply from PC, send again',
        RequestPhase.notSent => 'Not sent: ${error ?? 'network error'}',
        RequestPhase.phone => 'The phone is answering...',
      };

  /// Whether the user may resend it (same rid).
  bool get resendable =>
      phase == RequestPhase.stalled || phase == RequestPhase.notSent;
}

/// A request the relay answered `ok:false`.
class RelayFailure {
  /// Wraps [result] for the request [kind] with [body].
  new(this.kind, this.body, this.result);

  /// The request kind.
  final String kind;

  /// Its body, kept so a `retry:true` error can be sent again (new rid).
  final Json body;

  /// The result.
  final RelayResult result;

  /// The error code.
  String? get code => result.code;

  /// Whether sending again may work.
  bool get retry => result.retry;

  /// The words to show: the relay's own, plus any extra it gave.
  String get text {
    final base = result.error ?? 'The relay refused it (${code ?? 'error'})';
    final note = readString(result.raw['note']);
    final resets = _resetsAt(result.raw['resets_at']);
    return [
      base,
      if (note != null && note != base) note,
      if (resets != null) 'Claude is back $resets',
    ].join('\n');
  }

  // The contract does not type `resets_at`: unix ms (as every other time)
  // or a preformatted string are both shown.
  static String? _resetsAt(Object? value) {
    final ms = readInt(value);
    if (ms != null) {
      final t = DateTime.fromMillisecondsSinceEpoch(ms);
      // `asOf` is "◷ HH:MM" now: keep the bare clock time.
      return 'at ${asOf(t).substring(kAsOf.length + 1)}';
    }
    return switch (readString(value)) {
      final String s => 'at $s',
      null => null,
    };
  }
}
