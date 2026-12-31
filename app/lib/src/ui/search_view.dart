/// The one extra tab of a problem on the phone: look something up.
///
/// The same sites as on the PC ([kSearchSites]), with one difference: the
/// search is DuckDuckGo's plain page. Its full page plays videos in place,
/// and here a rule can only judge pages, not parts of one.
///
/// No words (textgate): a close glyph; the rest is the page.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:leetcode_guard/src/search_sites.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Key of the button that goes back to the problem.
const kSearchCloseKey = Key('search-close');

/// Where the tab starts.
final Uri kSearchStart = Uri.parse('https://html.duckduckgo.com/html/');

/// Whether the tab may show [url], in the page or in a frame of it.
bool isSearchPage(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (uri.userInfo.isNotEmpty || uri.hasPort) return false;
  final host = uri.host;
  if (host == 'duckduckgo.com' || host.endsWith('.duckduckgo.com')) {
    // `/l/` is how a result leaves the search for its own site.
    return host == kSearchStart.host || uri.path == '/l/';
  }
  return kSearchSites.any((it) => host == it || host.endsWith('.$it'));
}

/// A new tab on the search page. It lives as long as the problem does, so
/// going back and forth keeps the page.
WebViewController openSearchTab() {
  final web = WebViewController();
  unawaited(_start(web));
  return web;
}

Future<void> _start(WebViewController web) async {
  await web.setJavaScriptMode(JavaScriptMode.unrestricted);
  await web.setNavigationDelegate(
    NavigationDelegate(
      onNavigationRequest: (request) => isSearchPage(request.url)
          ? NavigationDecision.navigate
          : NavigationDecision.prevent,
    ),
  );
  await web.loadRequest(kSearchStart);
}

/// The tab [web], full screen.
class SearchView extends StatelessWidget {
  /// Creates the view over [web].
  const new({required this.web, super.key});

  /// The tab, from [openSearchTab].
  final WebViewController web;

  Future<void> _back(NavigatorState navigator) async {
    if (await web.canGoBack()) {
      await web.goBack();
    } else if (navigator.mounted) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_back(Navigator.of(context)));
    },
    child: AppPage(
      actions: [
        // The system's own back goes to the last web page.
        IconButton(
          key: kSearchCloseKey,
          icon: const Icon(Icons.close, semanticLabel: 'Back to the problem'),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      body: WebViewWidget(controller: web),
    ),
  );
}
