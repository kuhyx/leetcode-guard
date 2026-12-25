/// What the parts of the lock ask of each other: the window, the hold on the
/// screen, study mode and the lock itself. Each part is tested with fakes of
/// the others.
library;

import 'package:leetcode_guard/guard/browser.dart';
import 'package:leetcode_guard/guard/escape_tracker.dart';
import 'package:leetcode_guard/guard/gate.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/lock_deps.dart';
import 'package:leetcode_guard/guard/review_due.dart';
import 'package:leetcode_guard/guard/strip_text.dart';
import 'package:leetcode_guard/guard/view_model.dart';

/// What one press sent the user to the tutor for: the due cards of a unit
/// being solved when `review`, else its theory.
typedef TutorTask = ({String unit, bool review});

/// The program that holds the exercise on the screen.
abstract interface class ScreenHold {
  /// What the held tutor is for; null with a page or the rework chat.
  TutorTask? get task;

  /// The program in charge; null after [stop] and [giveUp].
  Child? get process;

  /// Whether the screen is held now.
  bool get active;

  /// Whether there is an extra tab to turn to: LeetCode is held, not the tutor.
  bool get hasTab;

  /// Puts LeetCode or the extra tab in front.
  void turnTab();

  /// Whether a hold can work here: built, never failed, and i3 is set up.
  Future<bool> ready();

  /// Holds LeetCode's [url], in place of any hold before it. Null when it did
  /// not start.
  Future<Child?> start(String url);

  /// Holds the tutor on [route]; [task] stays readable.
  Future<Child?> startTutor(String route, TutorTask? task);

  /// Lets go of the screen. Never waits; a second call does nothing.
  void stop();

  /// It failed: never again in this lock, and i3's shortcuts work again.
  Future<void> giveUp();
}

/// The window, as the rules see it.
abstract interface class LockScreen {
  /// Takes the lock off the screen so that the exercise can be worked on, with
  /// the exercise [held] or in a plain window. False: it is still there.
  Future<bool> suspend({required bool held});

  /// Puts the lock back. False when it could not take the input again.
  Future<bool> resume();

  /// Shows [model].
  void paint(ViewModel model);

  /// Puts [mark] on the status line in the colour of danger.
  void warn(String mark);

  /// Shows the study strip, or takes it away when [text] is null.
  void strip(StripText? text);

  /// Whether a form for a way out is open.
  bool get formOpen;

  /// Asks for a written reason by the rules of [tracker]; [granted] gets it
  /// once it is accepted and recorded.
  void openForm(EscapeTracker tracker, void Function(String reason) granted);

  /// Lets go for good.
  void close();
}

/// The lock, as study mode sees it.
abstract interface class LockHost {
  /// What the lock was given.
  LockDeps get deps;

  /// This run.
  RunState get run;

  /// The window.
  LockScreen get screen;

  /// The credits and charges, as last polled.
  Ledger get ledger;

  /// What the window shows.
  ViewModel get model;

  /// The due cards, as last polled; null when nothing asked for them.
  DueRead? get review;

  /// Whether a restart may come back in study mode; the evening lock and the
  /// preview say no.
  bool get remembersStudy;

  /// Whether the browser reported a solve that is being checked.
  bool get verifying;

  /// Whether the browser's bell does not work.
  bool get bellDown;

  /// Today's answer of the gate.
  GateDecision decision();

  /// Marks a failure on the status line and logs [message]; [url] is shown,
  /// so that it can be typed by hand.
  void say(String message, {String? url});

  /// The tutor could not be opened for the due cards: show the problems.
  void fallOpenReview();

  /// The tutor could not be opened for the theory: say so on its button.
  void learnUnavailable(String reason);
}

/// Study mode, as the lock sees it.
abstract interface class StudyMode {
  /// Whether the lock is off the screen for an exercise.
  bool get active;

  /// Opens one problem, or the tutor when [url] is a review route.
  Future<void> openProblem(String url);

  /// Opens the tutor on [route]. False when it could not be started.
  Future<bool> openLearn(String route);

  /// Opens the chat about the failed problem [slug].
  Future<void> openRework(String slug);

  /// Ends study mode for a real reason (the button, a solve, too long away):
  /// a restart does not come back to it. Whether it was on.
  Future<bool> backToLock();

  /// Paints the strip again; with [counts] when the poll has just read them.
  void refreshStrip([({int hollow, int? filled})? counts]);

  /// After a repaint: back to the lock once the held tutor's task is done.
  Future<void> returnWhenLearnt();

  /// Comes back to study mode after a restart. False: the lock is on.
  Future<bool> resumeAfterRestart();

  /// The lock is closing: lets go of the screen, and leaves the marker for a
  /// restart where there is one.
  Future<void> windDown();
}
