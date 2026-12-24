/// One accepted solve, as LeetCode lists it (`_submissions.py`).
library;

/// An accepted submission.
class AcSubmission {
  /// A submission from LeetCode's list.
  const new({
    required this.id,
    required this.title,
    required this.slug,
    required this.timestamp,
    required this.lang,
  });

  /// LeetCode's own id: a credit is keyed on it, so asking twice adds nothing.
  final String id;

  /// The problem's title.
  final String title;

  /// The problem's name in its address.
  final String slug;

  /// When, in Unix seconds.
  final int timestamp;

  /// The language it was solved in.
  final String lang;
}
