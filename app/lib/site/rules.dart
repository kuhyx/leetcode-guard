/// The gate's scoring rules for the browser version, ported from
/// `leetcode_guard/_daycost.py`, `_balance.py`, `_debt.py`, `_gate.py` and
/// `_projection.py` (current prices only: nothing here predates them).
///
/// Days are UTC midnights standing for the visitor's local calendar days.
library;

/// Credits one solve of each difficulty is worth.
const kWeights = {'Easy': 1, 'Medium': 2, 'Hard': 4};

/// The Tue-Thu price.
const kBasePrice = 2;

/// The calendar day of [time], as a UTC midnight.
DateTime dayOf(DateTime time) => DateTime.utc(time.year, time.month, time.day);

/// `yyyy-mm-dd`.
String dayKey(DateTime day) => day.toIso8601String().substring(0, 10);

/// The day [key] names.
DateTime parseDay(String key) => dayOf(DateTime.parse(key));

/// Base price of [day]: Tue-Thu 2, Mon/Fri 3, Sat/Sun 4.
int dayCost(DateTime day) => switch (day.weekday) {
  DateTime.saturday || DateTime.sunday => 2 * kBasePrice,
  DateTime.monday || DateTime.friday => kBasePrice + 1,
  _ => kBasePrice,
};

/// Whether debt makes [day] one credit dearer (never Tue-Thu).
bool surchargeApplies(DateTime day) =>
    day.weekday < DateTime.tuesday || day.weekday > DateTime.thursday;

/// One accepted solve the visitor logged.
class LoggedSolve {
  /// A solve of [title] on [day].
  const new({
    required this.day,
    required this.title,
    required this.level,
    required this.lang,
  });

  /// Reads one stored row.
  factory fromJson(Map<String, Object?> json) => LoggedSolve(
    day: json['day']! as String,
    title: json['title']! as String,
    level: json['level']! as String,
    lang: json['lang']! as String,
  );

  /// `yyyy-mm-dd`.
  final String day;

  /// What the visitor typed.
  final String title;

  /// Easy, Medium or Hard.
  final String level;

  /// The language used.
  final String lang;

  /// Credits it is worth.
  int get weight => kWeights[level] ?? 1;

  /// The stored row.
  Map<String, Object?> toJson() => {
    'day': day,
    'title': title,
    'level': level,
    'lang': lang,
  };
}

/// The whole stored record. Balance and debt are derived, never stored.
class Ledger {
  /// A record that began on [start].
  new({
    required this.start,
    List<LoggedSolve>? solves,
    Map<String, int>? charges,
  }) : solves = solves ?? [],
       charges = charges ?? {};

  /// Reads the stored record; throws on a damaged one.
  factory fromJson(Map<String, Object?> json) => Ledger(
    start: json['start']! as String,
    solves: [
      for (final row in json['solves']! as List<Object?>)
        LoggedSolve.fromJson(row! as Map<String, Object?>),
    ],
    charges: (json['charges']! as Map<String, Object?>).cast<String, int>(),
  );

  /// The first day the gate was in force.
  final String start;

  /// Every logged solve, oldest first.
  final List<LoggedSolve> solves;

  /// Credits taken, by paid day.
  final Map<String, int> charges;

  /// The stored form.
  Map<String, Object?> toJson() => {
    'start': start,
    'solves': [for (final s in solves) s.toJson()],
    'charges': charges,
  };

  /// Credits ever earned.
  int get earned => solves.fold(0, (sum, s) => sum + s.weight);

  /// Credits ever spent.
  int get spent => charges.values.fold(0, (sum, n) => sum + n);

  /// Credits in hand.
  int get available => earned - spent;

  /// What the uncharged days before [today] are owed.
  ({int owed, int repaid, int outstanding, int missedDays}) debt(
    DateTime today,
  ) {
    var owed = 0;
    var missed = 0;
    for (
      var day = parseDay(start);
      day.isBefore(today);
      day = day.add(const Duration(days: 1))
    ) {
      if (charges.containsKey(dayKey(day))) continue;
      owed += dayCost(day);
      missed++;
    }
    var repaid = 0;
    for (final MapEntry(:key, :value) in charges.entries) {
      final extra = value - dayCost(parseDay(key));
      if (extra > 0) repaid += extra;
    }
    final left = owed - repaid;
    return (
      owed: owed,
      repaid: repaid,
      outstanding: left > 0 ? left : 0,
      missedDays: missed,
    );
  }

  /// The extra credit debt adds to [today].
  int surcharge(DateTime today) =>
      debt(today).outstanding > 0 && surchargeApplies(today) ? 1 : 0;

  /// What [today] costs.
  int cost(DateTime today) => dayCost(today) + surcharge(today);

  /// Takes today's price once the balance covers it.
  bool settle(DateTime today) {
    final key = dayKey(today);
    final price = cost(today);
    if (charges.containsKey(key) || available < price) return false;
    charges[key] = price;
    return true;
  }

  /// Removes a solve logged [today] and settles the day again. Older solves
  /// stay: their credits may already have paid for a day.
  void remove(LoggedSolve solve, DateTime today) {
    if (solve.day != dayKey(today) || !solves.remove(solve)) return;
    charges.remove(solve.day);
    settle(today);
  }
}

/// What it takes to be paid up on [target].
Map<String, Object?> projectionTo(
  Ledger ledger,
  DateTime today,
  DateTime target,
) {
  final paid = ledger.charges.containsKey(dayKey(today));
  final first = paid ? today.add(const Duration(days: 1)) : today;
  var gated = 0;
  var base = 0;
  var surcharged = 0;
  for (
    var day = first;
    !day.isAfter(target);
    day = day.add(const Duration(days: 1))
  ) {
    gated++;
    base += dayCost(day);
    if (surchargeApplies(day)) surcharged++;
  }
  final debt = ledger.debt(today).outstanding;
  final available = ledger.available;
  final repaid = debt < surcharged ? debt : surcharged;
  int positive(int n) => n > 0 ? n : 0;
  return {
    'target': dayKey(target),
    'first_day': dayKey(first),
    'gated_days': gated,
    'free_days': 0,
    'sick_days': 0,
    'base_cost': base,
    'debt': debt,
    'available': available,
    'required': positive(base + debt - available),
    'rules_demand': positive(base + repaid - available),
    'debt_left_by_rules': debt - repaid,
  };
}

/// The dates a projection is offered for: 90 days, then 12 month ends.
List<DateTime> projectionTargets(DateTime today) => {
  for (var i = 0; i < 90; i++) today.add(Duration(days: i)),
  for (var i = 1; i <= 12; i++) DateTime.utc(today.year, today.month + i, 0),
}.where((d) => !d.isBefore(today)).toList()..sort();
