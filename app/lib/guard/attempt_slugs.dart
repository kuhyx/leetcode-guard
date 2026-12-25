/// The cached problem pool's slugs, to check a heartbeat against
/// (`_attempt_slugs.py`).
library;

import 'dart:io';

import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/problem_pool.dart';

/// The slugs of the pool in one file, read again only when the file changes.
class SlugIndex {
  /// The slugs of the pool cache at [path]; nothing is read yet.
  new(this.path);

  /// The pool cache.
  final String path;

  (DateTime, DateTime, int)? _stamp;
  Set<String>? _slugs;
  var _warned = false;

  /// The pool's slugs, or null when the cache cannot be used. The caller then
  /// writes nothing: an unknown slug cannot be told from a known one.
  Set<String>? current() {
    final stat = FileStat.statSync(path);
    if (stat.type == FileSystemEntityType.notFound) {
      _stamp = null;
      _slugs = null;
      _warnOnce();
      return null;
    }
    final stamp = (stat.modified, stat.changed, stat.size);
    if (stamp != _stamp) {
      _stamp = stamp;
      final pool = ProblemPool.load(path, null);
      _slugs = pool == null
          ? null
          : {for (final problem in pool.problems) problem.slug};
      if (_slugs != null) _warned = false;
    }
    if (_slugs == null) _warnOnce();
    return _slugs;
  }

  /// Once per outage: a heartbeat comes every minute.
  void _warnOnce() {
    if (_warned) return;
    _warned = true;
    guardLog(
      'pool cache $path is missing or unreadable; heartbeats cannot be '
      'validated, so none is recorded',
    );
  }
}
