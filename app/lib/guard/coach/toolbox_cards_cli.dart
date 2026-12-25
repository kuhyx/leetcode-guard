/// The command line of the toolbox cards
/// (`leetcode_coach/toolbox_cards.py`).
///
/// `cards <name>...` prints the JSON that the card builder reads; `add` is how
/// the coach writes a new entry. The printed lines are its interface.
library;

import 'package:leetcode_guard/guard/coach/python_text.dart';
import 'package:leetcode_guard/guard/coach/toolbox_cards.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';
import 'package:leetcode_guard/guard/sync_records.dart';

const _usage = {
  'toolbox_cards': 'usage: toolbox_cards [-h] {cards,add} ...',
  'toolbox_cards cards': 'usage: toolbox_cards cards [-h] names [names ...]',
  'toolbox_cards add':
      'usage: toolbox_cards add [-h] [--alias ALIAS] --property PROPERTY\n'
      '                         [--define P=MEANING] name',
};

/// What argparse would end the program on: 0 for help, 2 for a wrong line.
class _Stop implements Exception {
  const new(this.program, [this.error]);

  final String program;
  final String? error;
}

final _negative = RegExp(r'^-\.?\d');

/// The options of one (sub)command that [token] may mean, and the value it
/// carries; null when the token is no option.
(String, String?)? _option(String program, String token, List<String> options) {
  if (token.length < 2 || !token.startsWith('-')) return null;
  final at = token.indexOf('=');
  final name = at < 0 ? token : token.substring(0, at);
  final value = at < 0 ? null : token.substring(at + 1);
  if (name == '-h') return ('--help', value);
  if (token.startsWith('-h')) return ('--help', null);
  if (name.startsWith('--')) {
    final found = options.where((one) => one.startsWith(name));
    if (found.length == 1) return (found.single, value);
  }
  if (_negative.hasMatch(token) || token.contains(' ')) return null;
  return ('', null);
}

/// Reads [args] of [program]: what each of [options] got, and the words.
/// The first run of words is `words`, later ones are `extras`.
({Map<String, List<String>> values, List<String> words, List<String> extras})
_read(
  String program,
  List<String> args,
  List<String> options, {
  required int most,
}) {
  final values = {for (final option in options) option: <String>[]};
  final words = <String>[];
  final extras = <String>[];
  var literal = false;
  var closed = false;
  for (var at = 0; at < args.length; at++) {
    final token = args[at];
    if (!literal && token == '--') {
      literal = true;
      continue;
    }
    final option = literal ? null : _option(program, token, options);
    if (option == null) {
      (closed || words.length >= most ? extras : words).add(token);
      continue;
    }
    closed = words.isNotEmpty;
    final (name, value) = option;
    if (name.isEmpty) {
      extras.add(token);
    } else if (name == '--help') {
      if (value != null) {
        throw _Stop(
          program,
          'argument -h/--help: ignored explicit argument ${pythonRepr(value)}',
        );
      }
      throw _Stop(program);
    } else if (value != null) {
      values[name]!.add(value);
    } else {
      final next = at + 1 < args.length ? args[at + 1] : null;
      if (next == null ||
          next == '--' ||
          _option(program, next, options) != null) {
        throw _Stop(program, 'argument $name: expected one argument');
      }
      values[name]!.add(next);
      at++;
    }
  }
  return (values: values, words: words, extras: extras);
}

Map<String, String> _definitions(List<String> raw) {
  final bad = [
    for (final item in raw)
      if (!item.contains('=')) item,
  ];
  if (bad.isNotEmpty) {
    throw FormatException(
      '--define takes name=meaning, got: ${bad.join(', ')}',
    );
  }
  return {
    for (final item in raw)
      pythonStrip(item.substring(0, item.indexOf('='))): pythonStrip(
        item.substring(item.indexOf('=') + 1),
      ),
  };
}

/// Runs `toolbox_cards` with [args] on the toolbox at [path]; the exit code.
int toolboxCardsMain(
  List<String> args, {
  required String path,
  required ToolboxLoader load,
  required void Function(String text) out,
  required void Function(String text) err,
}) {
  try {
    return _run(args, path: path, load: load, out: out, err: err);
  } on _Stop catch (stop) {
    final usage = _usage[stop.program]!;
    if (stop.error case final error?) {
      guardLog('toolbox_cards: wrong command line');
      err('$usage\n${stop.program}: error: $error');
      return 2;
    }
    out(usage);
    return 0;
  }
}

int _run(
  List<String> args, {
  required String path,
  required ToolboxLoader load,
  required void Function(String text) out,
  required void Function(String text) err,
}) {
  const top = 'toolbox_cards';
  final before = <String>[];
  var at = 0;
  for (; at < args.length; at++) {
    if (args[at] == '--') continue;
    final option = _option(top, args[at], ['--help']);
    if (option == null) break;
    if (option.$1 == '--help') throw const _Stop(top);
    before.add(args[at]);
  }
  if (at == args.length) {
    throw const _Stop(top, 'the following arguments are required: command');
  }
  final command = args[at];
  if (command != 'cards' && command != 'add') {
    throw _Stop(
      top,
      'argument command: invalid choice: ${pythonRepr(command)} '
      "(choose from 'cards', 'add')",
    );
  }
  final program = '$top $command';
  final adding = command == 'add';
  final line = _read(program, args.sublist(at + 1), [
    '--help',
    if (adding) ...['--alias', '--property', '--define'],
  ], most: adding ? 1 : args.length);
  final positional = adding ? 'name' : 'names';
  final missing = [
    if (line.words.isEmpty) positional,
    if (adding && line.values['--property']!.isEmpty) '--property',
  ];
  if (missing.isNotEmpty) {
    throw _Stop(
      program,
      'the following arguments are required: ${missing.join(', ')}',
    );
  }
  final extras = [...before, ...line.extras];
  if (extras.isNotEmpty) {
    throw _Stop(top, 'unrecognized arguments: ${extras.join(' ')}');
  }
  if (!adding) {
    try {
      final cards = cardsFor(line.words, path: path, load: load);
      out(unescapedJson(plainJson({'slug': toolboxSlug, 'cards': cards})));
      return 0;
    } on UnknownEntry catch (error) {
      guardLog('cards for an unknown entry: $error');
      err(error.message);
      return 1;
    }
  }
  try {
    final entry = appendEntry(
      line.words.single,
      line.values['--alias']!,
      line.values['--property']!,
      path: path,
      load: load,
      definitions: _definitions(line.values['--define']!),
    );
    final properties = (entry['properties']! as List<String>).join(', ');
    out('added ${pythonRepr(entry['name']! as String)}: $properties');
    return 0;
  } on FormatException catch (error) {
    guardLog('toolbox entry refused: ${error.message}');
    err('not added: ${error.message}');
    return 1;
  }
}
