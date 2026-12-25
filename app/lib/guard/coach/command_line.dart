/// The command lines of the coach's programs, read as Python's `argparse`
/// reads them (`fetch_problem.py`, `review_cli.py`): the same words are
/// accepted, and a refusal has the same `error:` line and exit code 2.
library;

import 'package:leetcode_guard/guard/coach/python_text.dart';

/// An option with a value, such as `--cause wall-active`.
typedef CommandOption = ({String name, bool needed, List<String>? choices});

/// The parser's own ending: `--help` (code 0) or a bad command line (code 2).
class CommandExit implements Exception {
  /// An ending with [code] and the text for stdout or stderr.
  const new(this.code, this.text);

  /// The process exit code.
  final int code;

  /// What to print: on stdout for code 0, else on stderr.
  final String text;

  /// Prints [text] where it belongs and gives [code].
  int report(StringSink out, StringSink err) {
    (code == 0 ? out : err).write(text);
    return code;
  }
}

/// One program, or one command of a program.
class CommandLine {
  /// A program called [name] that takes [words], then [options].
  const new(
    this.name, {
    this.about = '',
    this.words = const [],
    this.options = const [],
  });

  /// The program as the usage line names it.
  final String name;

  /// What `--help` says it does.
  final String about;

  /// The names of the words it must be given, in order.
  final List<String> words;

  /// Its options, `--help` apart.
  final List<CommandOption> options;

  /// The usage line.
  String get usage => [
    'usage: $name [-h]',
    for (final (name: option, :needed, :choices) in options)
      switch ('$option ${_valueName(option, choices)}') {
        final text => needed ? text : '[$text]',
      },
    ...words,
  ].join(' ');

  static String _valueName(String option, List<String>? choices) =>
      choices == null
      ? option.substring(2).toUpperCase()
      : '{${choices.join(',')}}';

  /// The ending for a command line that is wrong as [message] says.
  CommandExit refuse(String message) =>
      CommandExit(2, '$usage\n$name: error: $message\n');

  /// The ending for `--help`; [more] follows the usage line.
  CommandExit help([String more = '']) =>
      CommandExit(0, '$usage\n${about.isEmpty ? '' : '\n$about\n'}$more');

  /// The option [text] stands for, which may be shortened; null when none.
  String? _optionOf(String text) {
    if (text.startsWith('-h')) return '--help';
    final matches = [
      for (final option in ['--help', for (final o in options) o.name])
        if (option == text) option else if (option.startsWith(text)) option,
    ];
    return matches.length == 1 ? matches.single : null;
  }

  /// The values of [argv] by name. A word no one asked for goes to [extras],
  /// or is refused when that is null. Throws [CommandExit].
  Map<String, String> parse(List<String> argv, {List<String>? extras}) {
    final found = <String, String>{};
    final unknown = extras ?? <String>[];
    final open = [...words];
    var plainOnly = false;
    for (var i = 0; i < argv.length; i++) {
      final text = argv[i];
      if (text == '--' && !plainOnly) {
        plainOnly = true;
      } else if (plainOnly || !isOption(text)) {
        open.isEmpty ? unknown.add(text) : found[open.removeAt(0)] = text;
      } else {
        final equals = text.indexOf('=');
        final option = _optionOf(
          equals < 0 || !text.startsWith('--')
              ? text
              : text.substring(0, equals),
        );
        if (option == null) {
          unknown.add(text);
          continue;
        }
        if (option == '--help') throw help();
        final next = i + 1 < argv.length ? argv[i + 1] : null;
        if (equals < 0 && (next == null || isOption(next) || next == '--')) {
          throw refuse('argument $option: expected one argument');
        }
        final value = equals < 0 ? next! : text.substring(equals + 1);
        if (equals < 0) i++;
        final choices = options.firstWhere((o) => o.name == option).choices;
        if (choices != null && !choices.contains(value)) {
          throw refuse(badChoice(option, value, choices));
        }
        found[option] = value;
      }
    }
    final missing = [
      ...open,
      for (final (:name, :needed, choices: _) in options)
        if (needed && !found.containsKey(name)) name,
    ];
    if (missing.isNotEmpty) {
      throw refuse(
        'the following arguments are required: ${missing.join(', ')}',
      );
    }
    if (extras == null) refuseExtras(unknown);
    return found;
  }

  /// Throws the refusal of [unknown] words, if there are any.
  void refuseExtras(List<String> unknown) {
    if (unknown.isNotEmpty) {
      throw refuse('unrecognized arguments: ${unknown.join(' ')}');
    }
  }

  /// Whether [text] is an option and not a plain word.
  static bool isOption(String text) =>
      text.length > 1 &&
      text.startsWith('-') &&
      text != '--' &&
      !text.contains(' ') &&
      !RegExp(r'^-(?:\d+(?:_\d+)*(?:\.\d+(?:_\d+)*)?|\.\d+(?:_\d+)*)$')
          .hasMatch(text);

  /// The message for [value], which is none of [choices].
  static String badChoice(String what, String value, List<String> choices) =>
      'argument $what: invalid choice: ${pythonRepr(value)} '
      '(choose from ${choices.map(pythonRepr).join(', ')})';
}
