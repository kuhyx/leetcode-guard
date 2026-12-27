/// The coach on the phone itself, for when the PC cannot answer
/// (`DOCS-coach-phone.md`): what the app asks it, and what it gives back.
///
/// Nothing here reaches the guard. A turn is shown, kept on the phone, and
/// told to the PC later as a `phone_turn`; only the PC grades.
library;

/// The request kinds that the phone may answer. The rest needs the PC.
const phoneKinds = {'chat', 'hint'};

/// One turn to answer.
class PhoneQuestion {
  /// Asks for [kind] (`chat` or `hint`) about the problem [slug].
  const new({
    required this.id,
    required this.kind,
    required this.slug,
    this.title = '',
    this.text = '',
    this.steps = '',
    this.lines = const [],
  });

  /// The request's rid: the phone's run is named after it.
  final String id;

  /// One of [phoneKinds].
  final String kind;

  /// The problem.
  final String slug;

  /// Its name.
  final String title;

  /// kuhy's line (`chat` only).
  final String text;

  /// The five steps as the PC last graded them, one per line.
  final String steps;

  /// The talk so far, oldest first; `role` is `kuhy` or `coach`.
  final List<({String role, String text})> lines;
}

/// What the phone said; `by` is `claude` or `local` (the small model).
typedef PhoneReply = ({String text, String by});

/// The phone has no answer to show; the request waits for the PC.
class PhoneFailed implements Exception {
  /// Says why in [message], in words for kuhy.
  const new(this.message);

  /// Why, and what to do.
  final String message;

  @override
  String toString() => message;
}

/// Answers turns on the phone.
abstract interface class PhoneFallback {
  /// Whether Claude or the small model is there right now; [PhoneFailed]
  /// when claude-phone is there but cannot, saying what to do.
  Future<bool> ready();

  /// Withdraws the runs for the request [id], also an earlier app run's.
  Future<void> cancel(String id);

  /// The checked answer to [question]; [PhoneFailed] when there is none.
  Future<PhoneReply> answer(PhoneQuestion question);
}
