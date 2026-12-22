// coverage:ignore-file
// Bootstrap only, built with `-t lib/site/main.dart`: no sync, no error
// reports, no PC wrapper.

/// Entry point of the public browser version.
library;

import 'package:leetcode_guard/site/app.dart';
import 'package:leetcode_guard/site/store.dart';
import 'package:leetcode_guard/src/state/controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SiteStore(await SharedPreferences.getInstance());
  runApp(
    SiteGuardApp(
      store: store,
      controller: StatusController(source: store, cache: const NoCache()),
    ),
  );
}
