/// One line of the ledger, and its signature (`_ledger.py`).
///
/// `ac:<submission id>` is a credit: LeetCode's own id, so asking twice adds
/// nothing. `charge:<day>` is what a day cost. The other kinds are worth
/// nothing: `seen` (solved before the gate began), `bootstrap` (that those
/// were noted) and `progress` ("done N of M", read by earned_time only).
library;

import 'package:leetcode_guard/guard/signed_json.dart';

/// The kinds of entry; a kind not known here is kept and counts for nothing.
abstract final class Kind {
  /// Worth its amount, times the problem's difficulty.
  static const credit = 'credit';

  /// What a day took.
  static const charge = 'charge';

  /// Solved before the gate began.
  static const seen = 'seen';

  /// The first run noted the old solves.
  static const bootstrap = 'bootstrap';

  /// How far a day got that is still short.
  static const progress = 'progress';
}

/// Why a credit or a charge is there (`detail.source`).
abstract final class Source {
  /// A solve LeetCode reported, or a day paid with such solves.
  static const leetcode = 'leetcode';

  /// Noted by the very first run.
  static const seed = 'seed';

  /// The day was settled with the escape hatch.
  static const escape = 'escape';

  /// LeetCode itself was down.
  static const outage = 'leetcode-outage';

  /// The network was down.
  static const networkIncident = 'network-incident';

  /// Time with the tutor.
  static const theory = 'tutor-theory';
}

/// Which device writes here; only its own rows count without a readable key.
const deviceId = 'pc';

/// One signed entry; never changed once written.
class LedgerEntry {
  /// An entry with its signature, if any.
  const new({
    required this.id,
    required this.kind,
    required this.day,
    required this.createdAt,
    required this.amount,
    this.device = deviceId,
    this.detail = const {},
    this.signature,
    this.verified = false,
  });

  /// Unique, and the key that keeps an entry from being added twice.
  final String id;

  /// One of [Kind].
  final String kind;

  /// The local `YYYY-MM-DD` it belongs to.
  final String day;

  /// When it was written; for a human reader, never for day arithmetic.
  final String createdAt;

  /// Credits given or taken.
  final int amount;

  /// Which device wrote it.
  final String device;

  /// `title_slug`, `source` and the like.
  final Map<String, String> detail;

  /// The HMAC; null when there was no key to sign with.
  final String? signature;

  /// Whether [signature] fits. Decides only whether the entry counts, never
  /// whether it is kept.
  final bool verified;

  Map<String, Object?> get _signed => {
    'entry_id': id,
    'kind': kind,
    'day': day,
    'created_at': createdAt,
    'amount': amount,
    'device': device,
    'detail': detail,
  };

  /// As the file holds it.
  Map<String, Object?> toJson() => {..._signed, 'hmac': signature};

  /// A copy signed with [key]; unsigned when there is none.
  LedgerEntry sign(HmacKey? key) =>
      _with(key?.sign(_signed), verified: key != null);

  /// A copy that knows whether its signature fits [key].
  LedgerEntry check(HmacKey key) =>
      _with(signature, verified: key.verify(toJson()));

  LedgerEntry _with(String? signature, {required bool verified}) => LedgerEntry(
    id: id,
    kind: kind,
    day: day,
    createdAt: createdAt,
    amount: amount,
    device: device,
    detail: detail,
    signature: signature,
    verified: verified,
  );

  /// Reads a stored row; null when it is no entry.
  static LedgerEntry? fromJson(Object? row) {
    if (row case {
      'entry_id': final String id,
      'kind': final String kind,
      'day': final String day,
      'amount': final int amount,
    }) {
      final detail = row['detail'];
      final hmac = row['hmac'];
      return LedgerEntry(
        id: id,
        kind: kind,
        day: day,
        createdAt: '${row['created_at'] ?? ''}',
        amount: amount,
        device: '${row['device'] ?? ''}',
        detail: {
          if (detail is Map)
            for (final MapEntry(:key, :value) in detail.entries)
              '$key': '$value',
        },
        signature: hmac is String ? hmac : null,
      );
    }
    return null;
  }
}
