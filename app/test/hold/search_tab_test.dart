import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/hold/search_tab.dart';

void main() {
  late Directory scratch;
  setUp(() => scratch = Directory.systemTemp.createTempSync('search'));
  tearDown(() => scratch.deleteSync(recursive: true));

  test('blocks every address but the listed sites', () {
    writeSearchFiles({'XDG_STATE_HOME': scratch.path});
    final home = '${scratch.path}/leetcode-guard/search';
    final policy = jsonDecode(
      File('$home/policies/search.json').readAsStringSync(),
    ) as Map<String, Object?>;
    expect(policy['URLBlocklist'], ['*', 'chrome://*']);
    expect(policy['URLAllowlist'], kSearchSites);
    expect(kSearchSites, contains('stackoverflow.com'));
    // The one folder of policies in there: another file could allow more.
    expect(Directory('$home/policies').listSync(), hasLength(1));

    final manifest = jsonDecode(
      File('$home/one_tab/manifest.json').readAsStringSync(),
    ) as Map<String, Object?>;
    expect(manifest['permissions'], ['tabs']); // or it cannot read an address
    final worker = (manifest['background']! as Map)['service_worker'];
    expect(File('$home/one_tab/$worker').readAsStringSync(), contains('tabs'));
  });

  test('the browser never starts without the policy over its folder', () {
    final command = searchCommand(const {'HOME': '/home/x'});
    const home = '/home/x/.local/state/leetcode-guard/search';
    final browser = command.indexOf('/usr/bin/chromium');
    expect(command.sublist(browser - 3, browser), [
      '--ro-bind',
      '$home/policies',
      '/etc/chromium/policies/managed',
    ]);
    expect(command, contains('--user-data-dir=$home/profile'));
    expect(command, contains('--class=$kSearchClass'));
    expect(command, contains('--load-extension=$home/one_tab'));
    expect(command.last, startsWith('https://${kSearchSites.first}'));
    expect(searchCommand(const {}), isNot(contains('null')));
  });
}
