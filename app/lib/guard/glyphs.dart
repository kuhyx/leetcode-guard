/// The signs of the lock: glyphs and numbers, no words (`_glyphs.py`).
///
/// Only signs of the basic plane that show as text: a colour emoji looks out
/// of place on the lock and is missing from many fonts.
library;

/// The signs, by what they mean.
abstract final class Glyph {
  /// A credit; also what a problem is worth (Easy 1, Medium 2, Hard 4).
  static const credit = '◆';

  /// What today costs.
  static const today = '☀';

  /// Credits owed for missed days.
  static const debt = '▼';

  /// A solve still needed, one sign each.
  static const owed = '○';

  /// Solved.
  static const solved = '✓';

  /// The guard sees LeetCode and waits for an accepted answer.
  static const watching = '◉';

  /// Something cannot be checked or went wrong; the log says what.
  static const blind = '⚠';

  /// A sick day.
  static const sick = '✚';

  /// A focus day.
  static const focus = '◎';

  /// The gate has not started yet.
  static const notStarted = '◷';

  /// The clock of this PC went backwards.
  static const clockBack = '◷↺';

  /// No LeetCode session: solved problems are not left out.
  static const signedOut = '⚿✗';

  /// Credits with a bad signature, not counted.
  static const refused = '◆✗';

  /// The key is unreadable, so signatures are not checked.
  static const unsigned = '◆⚠';

  /// This PC has no network.
  static const offline = '⇅✗';

  /// LeetCode is down, the network is not.
  static const siteDown = '☁✗';

  /// LeetCode answers.
  static const siteUp = '☁✓';

  /// Opens a page.
  static const open = '↗';

  /// A delayed check: a repaired idea is tried again. Not practice.
  static const delayedCheck = '⟳';

  /// The tutor has not taught this yet.
  static const theoryPending = '✎';

  /// The way out with a reason.
  static const escape = '⎋';

  /// Starts the unit's lesson in the tutor.
  static const learn = '▶';

  /// Opens the tutor's talk about this problem.
  static const rework = '?';

  /// Tutor cards are due.
  static const review = '↻';

  /// Cards marked as bad that hold the module.
  static const flagged = '⚑';

  /// Opens the subject's plan: there are no lessons yet.
  static const plan = '☰';

  /// The lessons do not exist yet.
  static const notReady = '◌';

  /// A count nobody could read; never shown as 0.
  static const unknown = '–';

  /// Minutes taught, this sign, the credit they buy.
  static const rate = '→';

  /// Closes.
  static const close = '✕';

  /// Ends the evening chain.
  static const endEvening = '☾';

  /// Goes back.
  static const back = '↩';

  /// LeetCode or the extra tab in front, as Ctrl+T does.
  static const otherTab = '⇄';

  /// Sends the form.
  static const submit = '✓';

  /// A command to type.
  static const console = '⌨';

  /// Where the command starts.
  static const prompt = '▸';

  /// Puts back.
  static const restore = '↺';

  /// Not allowed.
  static const noEntry = '⊘';

  /// Any problem.
  static const any = '∗';

  /// Between two parts of a line.
  static const sep = '  │  ';

  /// Times, before a count.
  static const times = '×';

  /// Minutes, after a number.
  static const minutes = '′';
}

/// From this many on, [dots] writes one sign and the count.
const dotCap = 8;

/// `○○○`, or one sign and the [count] when there are more than [dotCap].
String dots(int count, [String glyph = Glyph.owed]) => switch (count) {
  <= 0 => '',
  > dotCap => '$glyph${Glyph.times}$count',
  _ => glyph * count,
};

/// `◆`, `◆◆` or `◆◆◆◆`: the credit a solve is worth.
String weightMark(String difficulty) =>
    Glyph.credit *
    switch (difficulty) {
      'Medium' => 2,
      'Hard' => 4,
      _ => 1,
    };

/// The mark of a problem: `◆◆  48%`, after a pencil while its theory
/// [waits] and after a circle when it is a [delayed] check.
String problemMark(
  String difficulty,
  double acRate, {
  bool waits = false,
  bool delayed = false,
}) => [
  if (delayed) Glyph.delayedCheck,
  if (waits) Glyph.theoryPending,
  weightMark(difficulty),
  '${roundedEven(acRate)}%',
].join('  ');

/// [number] without decimals as Python writes it: a half goes to the even
/// side.
String roundedEven(double number) {
  final low = number.floorToDouble();
  final whole = number - low == 0.5 && low.toInt().isEven
      ? low
      : number.roundToDouble();
  return whole.toStringAsFixed(0);
}
