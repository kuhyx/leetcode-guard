/// What a day costs, and where a day begins (`_daycost.py`).
///
/// Prices are dated and never re-written: the debt prices every uncharged day
/// since the start, so a flat new price would make debt out of past days. The
/// reasons behind each price stand in the Python module until it goes.
library;

/// A calendar day with no time and no zone.
extension type const Day._(DateTime _utc) {
  /// The day [year]-[month]-[day].
  new(int year, int month, int day) : this._(DateTime.utc(year, month, day));

  /// The local day of [now]: a price must change at his midnight, not UTC's.
  factory local(DateTime now) {
    final here = now.toLocal();
    return Day(here.year, here.month, here.day);
  }

  /// Reads `YYYY-MM-DD`; null when [text] is no such day.
  ///
  /// Never throws: one bad day must not make the whole ledger unreadable,
  /// which would read as a balance of zero and lock him out. The caller says
  /// so in its log.
  static Day? parse(String text) {
    final parts = RegExp(r'^(\d{4})-(\d\d)-(\d\d)$').firstMatch(text);
    if (parts == null) return null;
    final [year, month, day] = [
      for (var i = 1; i <= 3; i++) int.parse(parts[i]!),
    ];
    final read = Day(year, month, day);
    // DateTime turns 31 June into 1 July; only a real day reads back the same.
    return read.key == text ? read : null;
  }

  /// `YYYY-MM-DD`, as in the ledger's entry ids.
  String get key => _utc.toIso8601String().substring(0, 10);

  /// Monday is 0, as in Python.
  int get weekday => _utc.weekday - 1;

  /// The English name, for the lock's sentences.
  String get weekdayName => const [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ][weekday];

  /// The day [days] later.
  Day plus(int days) => Day._(_utc.add(Duration(days: days)));

  /// Whether this day comes before [other].
  bool operator <(Day other) => _utc.isBefore(other._utc);
}

/// One era of day prices.
class Pricing {
  /// Prices by weekday, Monday first, and the price after a missed alarm.
  const new(this.costs, {required this.penaltyCost});

  /// The current shape round [base], the Tue-Thu price: Mon/Fri one more,
  /// Sat/Sun twice it.
  new tiered(int base)
    : this([
        base + 1,
        base,
        base,
        base,
        base + 1,
        2 * base,
        2 * base,
      ], penaltyCost: base + 1);

  /// What each weekday costs, Monday first.
  final List<int> costs;

  /// What a day costs at least once a missed ring took its discount away.
  final int penaltyCost;

  /// How many credits [day] takes.
  int cost(Day day) => costs[day.weekday];

  /// [day]'s price without the Tue-Thu discount; never below its own.
  int penalisedCost(Day day) =>
      cost(day) > penaltyCost ? cost(day) : penaltyCost;

  /// `Tue/Wed/Thu cost 2, Mon/Fri cost 3, Sat/Sun cost 4`.
  String describe() {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return [
      for (final price in costs.toSet().toList()..sort())
        '${[for (final (day, name) in names.indexed)
          if (costs[day] == price) name].join('/')} cost $price',
    ].join(', ');
  }
}

/// The Tue-Thu price now in force.
const currentBase = 2;

const _original = Pricing([1, 1, 1, 1, 1, 2, 2], penaltyCost: 2);
const _interim = Pricing([2, 1, 1, 1, 2, 2, 2], penaltyCost: 2);
final _interimFrom = Day(2026, 9, 21);

/// The first day the tiered price applies.
final repriceDate = Day(2026, 10, 7);

/// The prices of [day]'s era; [base] stands in for the live Tue-Thu price
/// (a what-if), which changes nothing that is owed for the past.
Pricing pricingFor(Day day, {int base = currentBase}) {
  if (day < _interimFrom) return _original;
  return day < repriceDate ? _interim : Pricing.tiered(base);
}

/// How many credits [day] takes.
int dayCost(Day day, {int base = currentBase}) =>
    pricingFor(day, base: base).cost(day);

/// Whether debt makes [day] one credit dearer: never on Tue, Wed and Thu.
bool surchargeApplies(Day day) => day.weekday == 0 || day.weekday > 3;

/// The terms of [day]'s price in the Tue-Thu price: a tiered price of base `p`
/// is `perBase * p + flat`.
({int perBase, int flat}) baseTerms(Day day) {
  final flat = Pricing.tiered(0).cost(day);
  return (perBase: Pricing.tiered(1).cost(day) - flat, flat: flat);
}
