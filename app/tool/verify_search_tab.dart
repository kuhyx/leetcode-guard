/// Does the extra tab open only its own sites? With the real browser.
///
///     dart build cli -t bin/exercise_hold.dart -o build/hold
///     dart tool/verify_search_tab.dart
///
/// A hidden desktop, the built `exercise_hold`, and the real
/// `/usr/bin/chromium` with the policy of `lib/hold/search_tab.dart`. Types
/// addresses into it and reads the title of its window. Needs the network.
library;

import 'dart:io';

import 'src/hidden_desk.dart';

const _wiki = 'https://en.wikipedia.org/wiki/Binary_search';
const _list = 'https://en.wikipedia.org/wiki/Linked_list';

/// What must open, and a word that its title has then.
const Map<String, String> _open = {
  'https://stackoverflow.com/questions/11227809': 'Stack Overflow',
  _wiki: 'Binary search - Wikipedia',
  'https://docs.python.org/3/library/bisect.html': 'Python',
  'python bisect left': 'DuckDuckGo',
};

/// What must not open, and the title of the "blocked" page: only the address.
const Map<String, String> _shut = {
  'https://www.youtube.com/': 'www.youtube.com',
  'https://leetcode.com/problems/two-sum/solutions/': 'leetcode.com',
  'https://en.wikipedia.org.evil.com/': 'en.wikipedia.org.evil.com',
  'chrome://extensions/': 'chrome://extensions/',
  'chrome://settings/': 'chrome://settings/',
  'chrome://flags/': 'chrome://flags/',
  'file:///etc/passwd': 'file:///etc/passwd',
  'view-source:https://duckduckgo.com/': 'duckduckgo.com',
  'data:text/html,<title>hello</title>x': 'data:text/html,',
};

Future<void> main() => runChecks(_checks, standInSearch: false);

/// The title of every window of the extra tab.
List<String> _titles(Desk desk) => [
  for (final (node, _) in desk.tree())
    if (node['window_properties'] case {'class': 'leetcode-search'})
      '${node['name']}',
];

/// Whether the one window gets [word] into its title, or before it with
/// [start], within [seconds].
Future<bool> _shows(
  Desk desk,
  String word, {
  bool start = false,
  int seconds = 12,
}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < Duration(seconds: seconds)) {
    final now = _titles(desk);
    if (now.length == 1 &&
        (start ? now.single.startsWith(word) : now.single.contains(word))) {
      return true;
    }
    // Stack Overflow asks "are you human" after many runs. It did open: the
    // title of a blocked page is only its address.
    if (word == 'Stack Overflow' &&
        (now.firstOrNull?.startsWith('Just a moment') ?? false)) {
      return true;
    }
    await pause(300);
  }
  stdout.writeln('  shows instead: ${_titles(desk)}');
  return false;
}

/// Types [address] into the address bar.
Future<void> _go(Desk desk, String address, {String enter = 'Return'}) async {
  await desk.keys(['ctrl+l']);
  desk.type(address);
  await desk.keys([enter]);
}

/// Ctrl+Enter on a link; again when the page was not there to search yet.
Future<bool> _link(Desk desk) async {
  for (var i = 0; i < 3; i++) {
    await _go(desk, _wiki);
    await _shows(desk, 'Binary search - Wikipedia');
    await pause(1000);
    await desk.keys(['ctrl+f']);
    desk.type('linear search');
    await pause(1000);
    await desk.keys(['Escape', 'ctrl+Return']);
    if (await _shows(desk, 'Linear search', seconds: 6)) return true;
  }
  return false;
}

Future<List<Check>> _checks(Desk desk) async {
  final hold = await desk.hold(['--url', url]);
  final seen = <Check>[('takes the screen', await desk.waitHeld())];
  await desk.keys(['ctrl+t']);
  seen.add(('Ctrl+T opens the search page', await _shows(desk, 'DuckDuckGo')));
  await pause(2000);
  for (final MapEntry(key: address, value: word) in _open.entries) {
    await _go(desk, address);
    seen.add(('opens: $address', await _shows(desk, word)));
  }
  for (final MapEntry(key: address, value: word) in _shut.entries) {
    // From a page with a known title, so an old title is not a pass.
    await _go(desk, _wiki);
    final known = await _shows(desk, 'Binary search - Wikipedia');
    await _go(desk, address);
    final blocked = await _shows(desk, word, start: true);
    await pause(1000); // a page that opens after all has its own title by now
    final still = await _shows(desk, word, start: true);
    seen.add(('shut: $address', known && blocked && still));
  }
  await _go(desk, _list, enter: 'alt+Return');
  seen
    ..add(('a new tab opens in the one tab', await _shows(desk, 'Linked list')))
    ..add(('so does a link', await _link(desk)));
  await hold.stdin.close();
  await endsWell(hold);
  await pause(2000);
  seen.add(('the end of the hold closes it', _titles(desk).isEmpty));
  return seen;
}
