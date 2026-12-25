import 'package:leetcode_guard/guard/lock_parts.dart';
import 'package:leetcode_guard/guard/view_model.dart';

import 'lock_fakes.dart';

/// A window that can break.
class RigWindow extends FakeWindow {
  bool brokenPaint = false;
  bool brokenWarn = false;

  @override
  void paint(ViewModel model) {
    if (brokenPaint) throw StateError('no surface');
    super.paint(model);
  }

  @override
  void warn(String mark) {
    if (brokenWarn) throw StateError('no surface');
    super.warn(mark);
  }
}

/// Study mode that notes what it is asked, and may hang or throw.
class FakeStudy implements StudyMode {
  final List<String> calls = [];

  /// What `backToLock` and `windDown` do.
  Future<void> Function() body = () async {};

  @override
  bool get active => false;

  @override
  Future<void> openProblem(String url) async => calls.add('open $url');

  @override
  Future<bool> openLearn(String route) async => true;

  @override
  Future<void> openRework(String slug) async => calls.add('rework $slug');

  @override
  Future<bool> backToLock() async {
    calls.add('back');
    await body();
    return true;
  }

  @override
  void refreshStrip([({int hollow, int? filled})? counts]) =>
      calls.add('strip');

  @override
  Future<void> returnWhenLearnt() async => calls.add('learnt');

  @override
  Future<bool> resumeAfterRestart() async {
    calls.add('resume');
    return true;
  }

  @override
  Future<void> windDown() async {
    calls.add('windDown');
    await body();
  }
}
