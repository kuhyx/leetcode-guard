/// Proves the browser extension in a real browser, against a mock leetcode.com.
///
///     dart run tool/verify_extension.dart beats|upgrade|nudge [browser]
///
/// - `beats`: the page reports the open problem to the listener of the guard:
///   on load, after a route change with no reload, at each tick, never from a
///   hidden tab, and with the slug and the tab only.
/// - `upgrade`: the same from an OLD profile. Chromium keeps the cached worker
///   of an unpacked extension across a new version and a restart when the file
///   name of the worker is the same. So the worker of 1.0.0 ran on, and no beat
///   came (found on the real profile, 2026-11-21).
/// - `nudge`: an accepted submission rings the bell of the lock, by fetch and
///   by XHR; an accepted run and a wrong answer do not. It needs port 8772, the
///   one address that the extension rings, so no lock may run on it: see
///   DOCS-scroll-and-nudge.md for a network of its own.
///
/// Headless and muted, with a throwaway profile. Exit 0: every check held.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'src/extension_rig.dart';

const _usage = 'usage: verify_extension.dart beats|upgrade|nudge [browser]';
const _nudgePort = 8772;

Future<void> main(List<String> args) async {
  final check = switch (args.firstOrNull) {
    'beats' => _beats,
    'upgrade' => _upgrade,
    'nudge' => _nudge,
    _ => null,
  };
  if (check == null || args.length > 2) {
    say(_usage);
    exit(2);
  }
  final browser = args.elementAtOrNull(1) ?? '/usr/bin/helium-browser';
  try {
    final failed = await withScratch((folder) => check(browser, folder));
    for (final line in failed) {
      say('FAIL $line');
    }
    exit(failed.isEmpty ? 0 : 1);
  } on SetupError catch (error) {
    say('FAIL $error');
    exit(1);
  }
}

void _page(HttpRequest request) => reply(
  request,
  '<!doctype html><title>mock</title><p>mock problem page</p>',
);

Map<String, dynamic> _body(Beat beat) =>
    jsonDecode(beat.body) as Map<String, dynamic>;

Future<List<String>> _beats(String browser, String folder) async {
  final site = await mockSite(folder, _page);
  final listener = await BeatListener.start();
  putExtension('$folder/extension', listener.port);
  final failed = await browsing(
    () async {
      final page = await Page.of('$folder/profile');
      for (final check in [_first, _route, _ticks, _hidden]) {
        final fault = await check(page, listener.beats);
        if (fault != null) return [fault];
      }
      await page.close();
      return <String>[];
    },
    browser: browser,
    profile: '$folder/profile',
    extension: '$folder/extension',
    site: site.port,
    devTools: true,
  );
  for (final beat in listener.beats) {
    final keys = _body(beat).keys.toList()..sort();
    if (keys.join(',') != 'slug,tab') {
      failed.add('a beat has the keys $keys, not slug and tab only');
      break;
    }
  }
  await site.close(force: true);
  await listener.close();
  if (failed.isEmpty) {
    say('PASS ${listener.beats.length} beats: load, route, tick, hidden, keys');
  }
  return failed;
}

Future<String?> _first(Page page, List<Beat> beats) async {
  if (!await waitFor(() => beats.isNotEmpty)) return 'no beat on load in 15 s';
  final beat = beats.first;
  final right =
      beat.method == 'POST' &&
      beat.path == '/beat' &&
      beat.origin.startsWith('chrome-extension://') &&
      _body(beat)['slug'] == problem &&
      _body(beat)['tab'] == 'description';
  return right ? null : 'the first beat is wrong: $beat';
}

Future<String?> _route(Page page, List<Beat> beats) async {
  final watch = Stopwatch()..start();
  await page.call('Runtime.evaluate', {
    'expression': 'history.pushState({}, "", "/problems/$problem/editorial/")',
  });
  final came = await waitFor(
    () => beats.any((beat) => _body(beat)['tab'] == 'editorial'),
    limit: const Duration(seconds: 3),
  );
  if (!came) return 'no beat of the editorial within 3 s of the route change';
  say('route change beat after ${watch.elapsedMilliseconds} ms');
  return null;
}

Future<String?> _ticks(Page page, List<Beat> beats) async {
  final seen = beats.length;
  final came = await waitFor(
    () => beats.length >= seen + 2,
    limit: const Duration(seconds: 9),
  );
  return came ? null : 'only ${beats.length - seen} ticks in 9 s, not 2';
}

Future<String?> _hidden(Page page, List<Beat> beats) async {
  await page.call('Target.createTarget', {'url': 'about:blank'});
  // A beat that was on its way at the switch must not count.
  await Future<void>.delayed(const Duration(milliseconds: 500));
  final quiet = beats.length;
  // Longer than the tick of 4 s.
  await Future<void>.delayed(const Duration(seconds: 5));
  if (beats.length != quiet) {
    return '${beats.length - quiet} beats while the tab was hidden';
  }
  await page.call('Page.bringToFront', {});
  final came = await waitFor(
    () => beats.length > quiet,
    limit: const Duration(seconds: 3),
  );
  return came ? null : 'no beat within 3 s of the tab in sight again';
}

/// The names of the cached worker scripts in [profile].
List<String> _cached(String profile) {
  final cache = Directory('$profile/Default/Service Worker/ScriptCache');
  if (!cache.existsSync()) return [];
  return [for (final file in cache.listSync()) file.path.split('/').last]
    ..sort();
}

/// The version of the worker that the preferences hold, empty for none.
///
/// Chromium writes it once the worker is registered, and not at once: a
/// browser that stops before it leaves no old worker to test against.
String _registered(String profile, String extension) {
  final file = File('$profile/Default/Preferences');
  if (!file.existsSync()) return '';
  if (jsonDecode(file.readAsStringSync()) case {
    'extensions': {'settings': final Map<String, dynamic> settings},
  }) {
    for (final entry in settings.values) {
      if (entry
          case {
            'path': final String path,
            'service_worker_registration_info': {
              'version': final Object version,
            },
          }
          when path == extension) {
        return '$version';
      }
    }
  }
  return '';
}

Future<List<String>> _upgrade(String browser, String folder) async {
  final (profile, extension) = ('$folder/profile', '$folder/extension');
  final site = await mockSite(folder, _page);
  final listener = await BeatListener.start();
  Future<bool> until(bool Function() done) => browsing(
    () => waitFor(done),
    browser: browser,
    profile: profile,
    extension: extension,
    site: site.port,
  );
  String state() =>
      '${_registered(profile, extension)}, ${_cached(profile).length} scripts';

  copyFolder('$repo/scripts/fixtures/extension_1_0_0', extension);
  final seeded = await until(
    () =>
        _cached(profile).isNotEmpty &&
        _registered(profile, extension).isNotEmpty,
  );
  if (!seeded) {
    throw const SetupError('the worker of 1.0.0 is not in the profile');
  }
  say('seeded   ${state()}');
  // The same folder: the id of an unpacked extension comes from its path.
  Directory(extension).deleteSync(recursive: true);
  putExtension(extension, listener.port);
  final watch = Stopwatch()..start();
  final came = await until(() => listener.beats.isNotEmpty);
  say(
    '${came ? 'first beat' : 'gave up'} after ${watch.elapsedMilliseconds} ms',
  );
  say('upgraded ${state()}');
  await site.close(force: true);
  await listener.close();
  if (!came) return ['no beat within 15 s of the upgrade'];
  say('PASS a beat came after the upgrade of a 1.0.0 profile');
  return [];
}

/// Asks for the verdict as LeetCode's own page does.
const _poll = '''
<!doctype html><title>mock</title><script>
const mode = new URLSearchParams(location.search);
const url = "/submissions/detail/" + mode.get("id") + "/check/";
if (mode.get("t") === "xhr") {
  const x = new XMLHttpRequest(); x.open("GET", url); x.send();
} else { fetch(url); }
</script>''';

Future<List<String>> _nudge(String browser, String folder) async {
  final clock = Stopwatch()..start();
  final failed = <String>[];
  for (final (name, transport, id, verdict, rings) in [
    ('fetch-accepted', 'fetch', '101', 'Accepted', true),
    ('xhr-accepted', 'xhr', '102', 'Accepted', true),
    ('run-accepted', 'fetch', 'runcode_103', 'Accepted', false),
    ('fetch-wrong', 'fetch', '104', 'Wrong Answer', false),
  ]) {
    Duration? served;
    Duration? rang;
    final site = await mockSite(folder, (request) {
      final path = request.uri.path;
      if (path.startsWith('/problems/')) {
        reply(request, _poll);
      } else if (path == '/submissions/detail/$id/check/') {
        served = clock.elapsed;
        reply(
          request,
          jsonEncode({
            'state': 'SUCCESS',
            'status_msg': verdict,
            'status_code': verdict == 'Accepted' ? 10 : 11,
          }),
          type: ContentType.json,
        );
      } else {
        request.response.statusCode = HttpStatus.notFound;
        unawaited(request.response.close());
      }
    });
    final HttpServer bell;
    try {
      bell = await HttpServer.bind(InternetAddress.loopbackIPv4, _nudgePort);
    } on SocketException catch (error) {
      await site.close(force: true);
      throw SetupError('port $_nudgePort is taken, a lock runs? $error');
    }
    bell.listen((request) {
      final found = request.method == 'POST' && request.uri.path == '/nudge';
      if (found) rang ??= clock.elapsed;
      request.response.statusCode = found
          ? HttpStatus.noContent
          : HttpStatus.notFound;
      unawaited(request.response.close());
    });
    await browsing(
      () =>
          waitFor(() => rang != null, limit: Duration(seconds: rings ? 20 : 8)),
      browser: browser,
      profile: '$folder/$name',
      extension: '$repo/extension',
      site: site.port,
      url: 'https://leetcode.com/problems/$problem/?t=$transport&id=$id',
    );
    await bell.close(force: true);
    await site.close(force: true);
    final (asked, heard) = (served, rang);
    if (asked == null) {
      failed.add('$name: the verdict was never asked for');
    } else if (rings != (heard != null)) {
      failed.add('$name: should ring: $rings, rang: ${heard != null}');
    } else if (heard != null) {
      final ms = (heard - asked).inMicroseconds / 1000;
      say('PASS $name: rang ${ms.toStringAsFixed(1)} ms after the verdict');
    } else {
      say('PASS $name: the verdict came, the bell was silent');
    }
  }
  return failed;
}
