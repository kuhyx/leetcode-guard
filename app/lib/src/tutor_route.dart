/// The tutor links the lock may hand on: a lesson, a review or a
/// flagged card to correct.
///
/// Plain Dart (no Flutter) on purpose: the app builds these links, and the
/// desktop wrapper, which runs under plain `dart`, vets them again before it
/// starts the tutor.
library;

/// A tutor route the lock may open: a lesson, a review or a card edit, then
/// one or more plain path segments. The route arrives over the network, so
/// nothing else (a host, a query, a settings screen) is ever passed on.
final _tutorRoute = RegExp(
  r'^/(?:learn|review|edit|plan|rework)(?:/[A-Za-z0-9_-]+)+$',
);

/// The scheme and empty host a tutor link starts with.
const _tutorPrefix = 'kuhytutor://';

/// The tutor app's deep link for [route]: `/learn/s/m` becomes
/// `kuhytutor://learn/s/m`. Null for anything but a lesson or review route.
Uri? tutorUri(String? route) => route != null && _tutorRoute.hasMatch(route)
    ? Uri.parse('kuhytutor:/$route')
    : null;

/// The route inside the tutor link [url], the reverse of [tutorUri]:
/// `kuhytutor://review/s/m` gives `/review/s/m`. Null for anything else.
String? tutorRouteOf(String url) {
  if (!url.startsWith(_tutorPrefix)) return null;
  final route = url.substring(_tutorPrefix.length - 1);
  return _tutorRoute.hasMatch(route) ? route : null;
}
