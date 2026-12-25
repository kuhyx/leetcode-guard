/// How `review_cli.dart` reads its command line, with the texts of its
/// `argparse` as it wraps them at 80 columns.
part of 'review_cli.dart';

const _main = CommandLine(
  'review_cli',
  words: ['{review-list,review-finish,skeleton-open}', '...'],
);

const _commands = {
  'review-list': CommandLine('review_cli review-list'),
  'review-finish': CommandLine(
    'review_cli review-finish',
    words: ['slug'],
    options: [
      (name: '--cause', needed: true, choices: reviewCauses),
      (name: '--module', needed: false, choices: null),
    ],
  ),
  'skeleton-open': CommandLine(
    'review_cli skeleton-open',
    words: ['slug', 'unit'],
  ),
};

const _causeNames =
    '{statement,missing-idea,idea-to-code,debugging,interruption}';
const _indent = '                                ';
const _finishUsage =
    'usage: review_cli review-finish [-h]\n'
    '$_indent--cause $_causeNames\n'
    '$_indent[--module MODULE]\n'
    '${_indent}slug';
const _helpLine = '  -h, --help  show this help message and exit\n';

/// The `--help` text by command; the empty name is the program itself.
const _help = {
  '':
      'usage: review_cli [-h] {review-list,review-finish,skeleton-open} ...\n'
      '\n'
      'positional arguments:\n'
      '  {review-list,review-finish,skeleton-open}\n'
      '    review-list         flagged solves with their evidence\n'
      '    review-finish       close a review with its one cause\n'
      "    skeleton-open       log and print a unit's sheet\n"
      '\n'
      'options:\n'
      '  -h, --help            show this help message and exit\n',
  'review-list': 'usage: review_cli review-list [-h]\n\noptions:\n$_helpLine',
  'review-finish':
      '$_finishUsage\n'
      '\n'
      'positional arguments:\n'
      '  slug\n'
      '\n'
      'options:\n'
      '  -h, --help            show this help message and exit\n'
      '  --cause $_causeNames\n'
      '  --module MODULE       unit id; only with missing-idea\n',
  'skeleton-open':
      'usage: review_cli skeleton-open [-h] slug unit\n'
      '\n'
      'positional arguments:\n'
      '  slug\n'
      '  unit\n'
      '\n'
      'options:\n'
      '$_helpLine',
};

/// The command in [argv] and what it was given. Throws [CommandExit].
(String, Map<String, String>) _parse(List<String> argv) {
  final extras = <String>[];
  var command = '';
  try {
    var at = 0;
    for (; at < argv.length && CommandLine.isOption(argv[at]); at++) {
      // Only `--help` is known before the command.
      const CommandLine('review_cli').parse([argv[at]], extras: extras);
    }
    if (at < argv.length && argv[at] == '--') at++;
    if (at == argv.length) {
      throw _main.refuse('the following arguments are required: command');
    }
    final sub = _commands[argv[at]];
    if (sub == null) {
      throw _main.refuse(
        CommandLine.badChoice('command', argv[at], [..._commands.keys]),
      );
    }
    command = argv[at];
    final args = sub.parse(argv.sublist(at + 1), extras: extras);
    _main.refuseExtras(extras);
    return (command, args);
  } on CommandExit catch (end) {
    if (end.code == 0) throw CommandExit(0, _help[command]!);
    final finish = _commands['review-finish']!.usage;
    throw CommandExit(end.code, end.text.replaceFirst(finish, _finishUsage));
  }
}
