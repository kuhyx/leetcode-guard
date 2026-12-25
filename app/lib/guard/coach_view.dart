/// The coach-derived blocks of the Coach tab (`_coach_view.py`).
///
/// The coach package (`leetcode_coach.progress` and `how_to`) has no Dart
/// twin, so its functions come in from outside. No rule of it is derived here.
library;

import 'package:leetcode_guard/guard/files.dart';

/// What the coach answers, and the blocks made of it. Every block throws when
/// the coach does.
class Coach {
  /// The coach's functions, one for each that the Python module calls.
  const new({
    required this.loadClusters,
    required this.clusterProgress,
    required this.dueRetests,
    required this.retestCommand,
    required this.howTo,
  });

  /// `progress.load_clusters()`: the problems of each cluster, in order.
  final Map<String, List<Json>> Function() loadClusters;

  /// `progress.cluster_progress(folder)`.
  final Map<String, Json> Function(String folder) clusterProgress;

  /// `progress.due_retests(folder)`.
  final List<Json> Function(String folder) dueRetests;

  /// `how_to.retest_command(slug)`.
  final String Function(String slug) retestCommand;

  /// `how_to.block(first_cluster)`.
  final Json Function(String? firstCluster) howTo;

  /// Per cluster the coach's counts, its position and its problems.
  Json clusters(String folder) {
    final listed = loadClusters();
    return {
      for (final (order, MapEntry(key: name, value: stats)) in clusterProgress(
        folder,
      ).entries.indexed)
        name: {
          ...stats,
          'order': order,
          'problems': [for (final one in listed[name]!) _problem(one)],
        },
    };
  }

  /// The due re-tests, each with the command that starts it.
  List<Json> retests(String folder) => [
    for (final row in dueRetests(folder))
      {...row, 'command': retestCommand(row['slug']! as String)},
  ];

  /// The commands and the method, the first command on the first cluster.
  Json howToBlock() => howTo(loadClusters().keys.firstOrNull);

  static Json _problem(Json problem) {
    final slug = problem['slug']! as String;
    if (!problem.containsKey('id')) throw StateError('$slug has no id');
    return {
      'slug': slug,
      'number': problem['id'],
      'title': problem['title'],
      'url': 'https://leetcode.com/problems/$slug/',
    };
  }
}
