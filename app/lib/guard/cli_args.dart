/// The command line and the one-shot dispatch (`_cli_args.py`, with the two
/// flag rules of `_cli.main`).
///
/// The parser copies what argparse does for this command line: long options
/// may be shortened while they stay unique, a value may follow `=` or be the
/// next word, and the last of a repeated option wins.
library;

import 'dart:async';

import 'package:leetcode_guard/guard/cli_help.dart';

/// The parser's own ending: `--help` (code 0) or a bad command line (code 2).
class CliExit implements Exception {
  /// An ending with [code] and what goes to stdout and stderr.
  new(this.code, {this.out = '', this.err = ''});

  /// A bad command line, worded as argparse words it.
  new error(String message)
    : this(2, err: '${cliUsage}leetcode-guard: error: $message\n');

  /// The process exit code.
  final int code;

  /// The text for stdout, newlines included.
  final String out;

  /// The text for stderr, newlines included.
  final String err;
}

const List<String> _switches = [
  '--production',
  '--evening',
  '--probe',
  '--status',
  '--check',
  '--cache-statements',
  '--backfill-difficulty',
  '--login',
  '--sync',
  '--push-snapshot',
  '--flagged',
  '--json',
  '--repair-review-clear',
  '--tomorrow',
  '--verbose',
];

// In argparse's order, which is the order an ambiguity lists them in.
const List<String> _long = [
  '--help',
  '--production',
  '--evening',
  '--probe',
  '--status',
  '--by',
  '--price',
  '--goal',
  '--check',
  '--cache-statements',
  '--backfill-difficulty',
  '--max-fetch',
  '--login',
  '--sync',
  '--push-snapshot',
  '--flagged',
  '--json',
  '--postmortem-dry-run',
  '--repair-review-clear',
  '--tomorrow',
  '--verbose',
];

/// The parsed command line.
class CliArgs {
  final Set<String> _on = {};
  final Map<String, String> _text = {};

  /// `--price`, or null.
  int? price;

  /// `--max-fetch`.
  int maxFetch = 25;

  /// Every `--goal`, or null when there was none.
  List<String>? goal;

  /// Whether the switch [name] (such as `--probe`) was given.
  bool has(String name) => _on.contains(name);

  /// `--by`, or null.
  String? get by => _text['--by'];

  /// `--postmortem-dry-run`, or null.
  String? get postmortemDryRun => _text['--postmortem-dry-run'];
}

/// One word of the command line: `option` is null for a plain word, and an
/// option the parser does not know has `known` false.
typedef _Word = ({String text, String? option, String? value, bool known});

_Word _classify(String text) {
  _Word plain() => (text: text, option: null, value: null, known: false);
  _Word found(String option, String? value) =>
      (text: text, option: option, value: value, known: true);
  if (text.length < 2 || !text.startsWith('-')) return plain();
  if (_long.contains(text) || text == '-h') return found(text, null);
  final equals = text.indexOf('=');
  final head = equals < 0 ? text : text.substring(0, equals);
  final value = equals < 0 ? null : text.substring(equals + 1);
  if (value != null && (_long.contains(head) || head == '-h')) {
    return found(head, value);
  }
  if (text.startsWith('--')) {
    final matches = [
      for (final name in _long)
        if (name.startsWith(head)) name,
    ];
    if (matches.length > 1) {
      // Raised only when the parser gets this far: `-h` before it still helps.
      return found(
        head,
        'ambiguous option: $text could match ${matches.join(', ')}',
      );
    }
    if (matches.length == 1) return found(matches.single, value);
  } else if (text.startsWith('-h')) {
    return found('-h', text.substring(2));
  }
  if (RegExp(r'^-\.?\d').hasMatch(text) || text.contains(' ')) return plain();
  return (text: text, option: text, value: null, known: false);
}

/// Python's `repr` of a string, for the characters a command line holds.
String _repr(String text) {
  final quote = text.contains("'") && !text.contains('"') ? '"' : "'";
  final body = text
      .replaceAll(r'\', r'\\')
      .replaceAll(quote, '\\$quote')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\t', r'\t');
  return '$quote$body$quote';
}

int _int(String option, String text) {
  final trimmed = text.trim();
  final whole = RegExp(r'^[+-]?\d+(_\d+)*$').hasMatch(trimmed)
      ? int.tryParse(trimmed.replaceAll('_', ''))
      : null;
  if (whole == null) {
    throw CliExit.error('argument $option: invalid int value: ${_repr(text)}');
  }
  return whole;
}

/// Reads [argv]; throws [CliExit] for `--help` and for a bad command line.
CliArgs parseCliArgs(List<String> argv) {
  final end = argv.indexOf('--');
  final words = [
    for (final (index, text) in argv.indexed)
      if (end < 0 || index < end)
        _classify(text)
      else
        (text: text, option: null, value: null, known: false),
  ];
  final args = CliArgs();
  final extras = <String>[];
  for (var i = 0; i < words.length; i++) {
    final (:text, :option, :value, :known) = words[i];
    if (option == null || !known) {
      extras.add(text);
      continue;
    }
    // Only a shortening that several options start with is not one of them.
    if (option.startsWith('--') && !_long.contains(option)) {
      throw CliExit.error(value!);
    }
    final help = option == '-h' || option == '--help';
    if (help || _switches.contains(option)) {
      // `-hx` is help followed by an unknown `-x`, which help never reaches.
      final glued =
          text.startsWith('-h') &&
          !text.startsWith('-h=') &&
          !text.startsWith('-h-');
      if (value != null && !glued) {
        final name = help ? '-h/--help' : option;
        throw CliExit.error(
          'argument $name: ignored explicit argument ${_repr(value)}',
        );
      }
      if (help) throw CliExit(0, out: cliHelp);
      args._on.add(option);
      continue;
    }
    var given = value;
    if (given == null) {
      final next = i + 1 < words.length ? words[i + 1] : null;
      if (next == null || next.option != null || next.text == '--') {
        throw CliExit.error('argument $option: expected one argument');
      }
      given = next.text;
      i++;
    }
    switch (option) {
      case '--price':
        args.price = _int(option, given);
      case '--max-fetch':
        args.maxFetch = _int(option, given);
      case '--goal':
        (args.goal ??= []).add(given);
      default:
        args._text[option] = given;
    }
  }
  if (extras.isNotEmpty) {
    throw CliExit.error('unrecognized arguments: ${extras.join(' ')}');
  }
  if (args.has('--evening') && !args.has('--production')) {
    throw CliExit.error('--evening needs --production');
  }
  if (args.has('--json') && !args.has('--flagged')) {
    throw CliExit.error('--json needs --flagged');
  }
  return args;
}

/// One command: gives the exit code.
typedef CliRun = FutureOr<int> Function();

/// The one-shot commands, as the wiring passes them in.
typedef CliCommands = ({
  CliRun probe,
  FutureOr<int> Function({String? by, int? price, List<String>? goals}) status,
  CliRun check,
  CliRun login,
  CliRun sync,
  CliRun cacheStatements,
  FutureOr<int> Function({required int maxFetch}) backfillDifficulty,
  CliRun pushSnapshot,
  FutureOr<int> Function({required bool asJson}) flagged,
  CliRun repairReviewClear,
  CliRun tomorrow,
  FutureOr<int> Function(String unit) postmortemDryRun,
});

/// The first one-shot command the flags ask for, or null to lock. First match
/// wins, in this order.
CliRun? chosenCommand(CliArgs args, CliCommands commands) {
  final unit = args.postmortemDryRun ?? '';
  final table = <(bool, CliRun)>[
    (args.has('--probe'), commands.probe),
    (
      args.has('--status'),
      () => commands.status(by: args.by, price: args.price, goals: args.goal),
    ),
    (args.has('--check'), commands.check),
    (args.has('--login'), commands.login),
    (args.has('--sync'), commands.sync),
    (args.has('--cache-statements'), commands.cacheStatements),
    (
      args.has('--backfill-difficulty'),
      () => commands.backfillDifficulty(maxFetch: args.maxFetch),
    ),
    (args.has('--push-snapshot'), commands.pushSnapshot),
    (args.has('--flagged'), () => commands.flagged(asJson: args.has('--json'))),
    (args.has('--repair-review-clear'), commands.repairReviewClear),
    (args.has('--tomorrow'), commands.tomorrow),
    (unit.isNotEmpty, () => commands.postmortemDryRun(unit)),
  ];
  return table.where((entry) => entry.$1).firstOrNull?.$2;
}
