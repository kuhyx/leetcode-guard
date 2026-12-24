/// The coach over an open problem, so asking for help does not leave it.
library;

import 'package:leetcode_guard/src/coach/controller.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:leetcode_guard/src/ui/coach_live_card.dart';
import 'package:leetcode_guard/src/ui/coach_tab.dart';
import 'package:leetcode_guard/src/ui/status_suggestions.dart';
import 'package:material_ui/material_ui.dart';

/// The Coach tab as a page of its own, with a back button.
class CoachPage extends StatelessWidget {
  /// Creates the page over [status] and [coach]; [openUrl] opens links.
  const new({
    required this.status,
    required this.coach,
    required this.openUrl,
    super.key,
  });

  /// Holds the snapshot with the coach's logs.
  final StatusController status;

  /// The guided session.
  final CoachController coach;

  /// Opens a problem or a tutor link.
  final UrlOpener openUrl;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: Center(
        child: IconButton(
          icon: const Icon(Icons.close, semanticLabel: 'Back to the problem'),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
    ),
    body: ListenableBuilder(
      listenable: status,
      builder: (_, _) => CoachTab(
        coach: status.snapshot?.coach,
        openUrl: openUrl,
        session: CoachSessionLink(coach, openUrl),
      ),
    ),
  );
}
