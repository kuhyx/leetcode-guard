/// The one extra tab: a browser of its own that opens only the sites below.
///
/// It is not a tab of the everyday browser: that one is logged in everywhere,
/// and a rule for one of its tabs would be a rule for all of them. This one has
/// its own profile, and a sandbox gives it a browser policy that nobody else
/// sees: every address is blocked, `chrome://` too, except [kSearchSites].
/// `scripts/verify_search_tab.py` tries the ways out with the real browser.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/hold/hold_commands.dart';

/// `WM_CLASS` of the extra tab. `_focus_sight.py` knows the same name.
const kSearchClass = 'leetcode-search';

const _kStart = 'https://duckduckgo.com/';

/// What opens; a name covers its subdomains. kuhy said yes to this list on
/// 2026-12-24: web search, Stack Overflow, MDN, Wikipedia, language docs.
const kSearchSites = [
  'duckduckgo.com',
  'stackoverflow.com',
  'challenges.cloudflare.com', // Stack Overflow's "are you human" box
  'developer.mozilla.org',
  'wikipedia.org',
  // The official docs of the languages LeetCode takes.
  'cppreference.com',
  'dart.dev',
  'dev.mysql.com',
  'doc.rust-lang.org',
  'docs.oracle.com',
  'docs.python.org',
  'docs.racket-lang.org',
  'docs.ruby-lang.org',
  'docs.scala-lang.org',
  'docs.swift.org',
  'erlang.org',
  'go.dev',
  'hexdocs.pm',
  'kotlinlang.org',
  'learn.microsoft.com',
  'php.net',
  'postgresql.org',
  'typescriptlang.org',
];

const _kPolicy = <String, Object>{
  'URLBlocklist': ['*', 'chrome://*'],
  'URLAllowlist': kSearchSites,
  'DefaultSearchProviderEnabled': true,
  'DefaultSearchProviderName': 'DuckDuckGo',
  'DefaultSearchProviderSearchURL': '$_kStart?q={searchTerms}',
  // The folder this one covers says the same, for the PC's hosts blocker.
  'DnsOverHttpsMode': 'off',
  'IncognitoModeAvailability': 1,
  'BrowserGuestModeEnabled': false,
  'BrowserAddPersonEnabled': false,
  'BrowserSignin': 0,
  'DeveloperToolsAvailability': 2,
  'DownloadRestrictions': 3,
  'BackgroundModeEnabled': false,
  'PasswordManagerEnabled': false,
  'DefaultBrowserSettingEnabled': false,
};

const _kManifest = <String, Object>{
  'manifest_version': 3,
  'name': 'One tab',
  'version': '1.0',
  // Without it a tab has no `url` here, and the link would be lost.
  'permissions': ['tabs'],
  'background': {'service_worker': 'one_tab.js'},
};

const _kOneTab = '''
// A link that asks for a new tab opens in the one tab there is.
chrome.tabs.onCreated.addListener(async (tab) => {
  const first = (await chrome.tabs.query({})).find((it) => it.id !== tab.id);
  if (!first) return;
  const url = tab.pendingUrl || tab.url;
  if (/^https?:/.test(url)) {
    await chrome.tabs.update(first.id, {url, active: true});
  }
  await chrome.tabs.remove(tab.id);
});
''';

String _home(Map<String, String> env) {
  final state = env['XDG_STATE_HOME'] ?? '${env['HOME'] ?? ''}/.local/state';
  return '$state/leetcode-guard/search';
}

/// Writes the policy and the one-tab extension that [searchCommand] names.
void writeSearchFiles(Map<String, String> env) {
  final home = _home(env);
  for (final (path, text) in [
    ('policies/search.json', jsonEncode(_kPolicy)),
    ('one_tab/manifest.json', jsonEncode(_kManifest)),
    ('one_tab/one_tab.js', _kOneTab),
  ]) {
    File('$home/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }
}

/// The extra tab's browser on the search page.
///
/// Without the policy folder the sandbox does not start, so there is no way to
/// get this browser without its rules. Not through the `chromium` wrapper in
/// `/usr/local/bin`: it needs `sudo`, which a sandbox does not have.
List<String> searchCommand(Map<String, String> env) {
  final home = _home(env);
  return [
    ...kOwnScope,
    ...['bwrap', '--dev-bind', '/', '/', '--die-with-parent'],
    ...['--ro-bind', '$home/policies', '/etc/chromium/policies/managed'],
    env['EXERCISE_SEARCH'] ?? '/usr/bin/chromium',
    '--user-data-dir=$home/profile',
    '--class=$kSearchClass',
    '--load-extension=$home/one_tab',
    '--no-first-run',
    '--no-default-browser-check',
    '--hide-crash-restore-bubble', // the end of the hold kills it
    _kStart,
  ];
}
