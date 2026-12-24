/// A LeetCode problem inside this app (kuhy, 2026-11-27). At home the phone
/// has no browser, and the LeetCode app stops at its PairIP licence check
/// because the focus policy hides Play, so this view is how a lock row opens
/// a problem. It is no general browser: the page itself may only move to
/// https pages of leetcode.com and its subdomains.
///
/// Once LeetCode has said what is solved already, the phone stays here until
/// a new solve lands ([ExerciseWatch]). The search and the coach open over the
/// page, so the page and its check go on under them.
///
/// No words (textgate): glyphs and a progress bar.
library;

import 'dart:async';

import 'package:leetcode_guard/src/hold/exercise_watch.dart';
import 'package:leetcode_guard/src/hold/screen_hold.dart';
import 'package:leetcode_guard/src/hold/solve_probe.dart';
import 'package:leetcode_guard/src/problem_url.dart';
import 'package:leetcode_guard/src/ui/let_go_button.dart';
import 'package:leetcode_guard/src/ui/search_view.dart';
import 'package:leetcode_guard/src/ui/status_suggestions.dart';
import 'package:leetcode_guard/src/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Key of the button that closes the view.
const kLeetcodeCloseKey = Key('leetcode-close');

/// Key of the button that opens the search.
const kLeetcodeSearchKey = Key('leetcode-search');

/// Key of the button that opens the coach.
const kLeetcodeCoachKey = Key('leetcode-coach');

/// Builds the coach's page; its links go to the given opener.
typedef CoachPageBuilder = Widget Function(UrlOpener openUrl);

/// Whether the page may navigate to [url]: https on `leetcode.com` or one of
/// its subdomains, on the default port, with no user info.
bool isLeetcodePage(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (uri.userInfo.isNotEmpty || uri.hasPort) return false;
  return uri.host == 'leetcode.com' || uri.host.endsWith('.leetcode.com');
}

/// The page at [url], full screen.
class LeetcodeView extends StatefulWidget {
  /// Creates the view on [url].
  const new({
    required this.url,
    this.hold = const ScreenHold(),
    this.coach,
    this.openOther,
    super.key,
  });

  /// The problem page it opens on.
  final Uri url;

  /// Keeps the phone here.
  final ScreenHold hold;

  /// The coach's page; null hides its button.
  final CoachPageBuilder? coach;

  /// Opens a link of the coach that is no problem (the tutor).
  final UrlOpener? openOther;

  @override
  State<LeetcodeView> createState() => _LeetcodeViewState();
}

class _LeetcodeViewState extends State<LeetcodeView> {
  final _web = WebViewController();
  late final _watch = ExerciseWatch(hold: widget.hold);
  late final Timer _checks;
  WebViewController? _search;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _checks = Timer.periodic(kProbeEvery, (_) => _check());
    unawaited(_open());
  }

  @override
  void dispose() {
    _checks.cancel();
    _watch.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _web.addJavaScriptChannel(
      kSolveChannel,
      onMessageReceived: (message) =>
          unawaited(_watch.answered(solvedIds(message.message))),
    );
    await _web.setNavigationDelegate(
      NavigationDelegate(
        // Frames (Cloudflare's check, payment widgets) load freely; only the
        // page itself is held to leetcode.com.
        onNavigationRequest: (request) =>
            !request.isMainFrame || isLeetcodePage(request.url)
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
        onProgress: (percent) {
          if (mounted) setState(() => _progress = percent);
        },
        onPageFinished: (_) => _check(),
      ),
    );
    await _web.loadRequest(widget.url);
  }

  /// Asks the page what is solved, unless the app is out of sight: a call or
  /// a dark screen must not count as LeetCode's silence.
  void _check() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!mounted || _watch.over) return;
    if (state != null && state != AppLifecycleState.resumed) return;
    unawaited(_watch.asked());
    unawaited(_web.runJavaScript(kSolveProbe));
  }

  /// System back: a page back inside LeetCode first, then out of the view,
  /// but never out of a held one.
  Future<void> _back() async {
    if (await _web.canGoBack()) {
      await _web.goBack();
      return;
    }
    if (mounted && !_watch.held) Navigator.of(context).pop();
  }

  Future<void> _over(String name, Widget page) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => page,
    ),
  );

  /// A link of the coach: another problem takes this page's place, so there
  /// is never a second page with a hold of its own.
  Future<bool> _openFromCoach(Uri uri) async {
    if (!isProblemUrl(uri.toString())) {
      return await widget.openOther?.call(uri) ?? false;
    }
    final here = ModalRoute.of(context);
    Navigator.of(context).popUntil((route) => route == here);
    await _web.loadRequest(uri);
    return true;
  }

  Widget? _mark(BuildContext context) => switch (_watch.phase) {
    HoldPhase.solved => Icon(
      Icons.check_circle,
      color: statusColors(context).success,
      semanticLabel: 'Solved',
    ),
    HoldPhase.refused => const Icon(
      Icons.lock_open,
      semanticLabel: 'The phone is not held',
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_back());
    },
    child: ListenableBuilder(
      listenable: _watch,
      builder: (context, page) => Scaffold(
        appBar: AppBar(
          leading: _watch.held
              ? LetGoButton(onLetGo: () => unawaited(_watch.letGo()))
              : Center(
                  child: IconButton(
                    key: kLeetcodeCloseKey,
                    icon: const Icon(Icons.close, semanticLabel: 'Close'),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
          title: _mark(context),
          actions: [
            IconButton(
              key: kLeetcodeSearchKey,
              icon: const Icon(Icons.search, semanticLabel: 'Look it up'),
              onPressed: () => _over(
                '/search',
                SearchView(web: _search ??= openSearchTab()),
              ),
            ),
            if (widget.coach case final coach?)
              IconButton(
                key: kLeetcodeCoachKey,
                icon: const Icon(
                  Icons.school_outlined,
                  semanticLabel: 'Ask the coach',
                ),
                onPressed: () => _over('/coach', coach(_openFromCoach)),
              ),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(value: _progress / 100),
                )
              : null,
        ),
        body: page,
      ),
      child: WebViewWidget(controller: _web),
    ),
  );
}
