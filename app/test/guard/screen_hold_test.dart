import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/screen_hold.dart';
import 'package:test/test.dart';

import 'golden.dart';
import 'home.dart';

class _Input implements IOSink {
  new(this.calls);
  final List<Object?> calls;
  final closed = Completer<void>();

  @override
  void write(Object? object) => calls.add(object);

  @override
  Future<void> close() async => calls.add('close');

  @override
  Future<void> get done => closed.future;

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Process implements Process {
  new(this.calls, {this.out = ''}) : stdin = _Input(calls);
  final List<Object?> calls;
  final String out;
  final exit = Completer<int>();
  final signals = <ProcessSignal>[];

  @override
  final _Input stdin;

  @override
  Stream<List<int>> get stdout => Stream.value(utf8.encode(out));

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  Future<int> get exitCode => exit.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    signals.add(signal);
    calls.add('terminate');
    return true;
  }

  @override
  void noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A hold whose processes are fakes. A question is answered with [status].
class _Rig {
  new({String? program, this.status = 0, this.out = ''}) {
    final path = program ?? '${tempHome().home}/exercise_hold';
    if (program == null) put(path, '');
    hold = ExerciseHold(
      path,
      environment: {'I3SOCK': '/real', 'DISPLAY': ':9'},
      after: (delay, body) => timers.add((delay, body)),
      starter: start,
    );
  }

  int? status;
  final String out;
  bool fails = false;
  Completer<void>? gate;
  final calls = <Object?>[];
  final made = <_Process>[];
  final timers = <(Duration, void Function())>[];
  late final ExerciseHold hold;

  Future<Process> start(
    String program,
    List<String> arguments, {
    Map<String, String>? environment,
    bool includeParentEnvironment = true,
  }) async {
    if (fails) throw const ProcessException('x', []);
    expect(includeParentEnvironment, isFalse);
    final asks = program == 'i3-msg' || arguments.first == '--check';
    calls.add([
      [if (program == 'i3-msg') program, ...arguments],
      environment!.containsKey('I3SOCK'),
      environment['DISPLAY'],
    ]);
    final process = _Process(calls, out: out);
    made.add(process);
    if (asks && status != null) process.exit.complete(status);
    await gate?.future;
    return process;
  }
}

void main() {
  test('starts, writes and asks what Python does', () async {
    catchLog();
    final row = golden('study_holds').single as Map<String, dynamic>;
    final rig = _Rig();
    final hold = rig.hold;
    final tabs = <bool>[];
    await hold.ready();
    await hold.start('https://leetcode.com/problems/two-sum/');
    tabs.add(hold.hasTab);
    hold.turnTab();
    await hold.startTutor('/learn/a', (unit: 'u', review: false));
    tabs.add(hold.hasTab);
    expect(hold.task, (unit: 'u', review: false));
    await hold.giveUp();
    hold.stop();
    tabs.add(await hold.ready());
    // The golden names the program in its first call.
    final expected = row['calls'] as List<dynamic>;
    ((expected.first as List<dynamic>).first as List<dynamic>).remove(
      'exercise_hold',
    );
    expect(rig.calls, expected);
    expect(tabs, row['tabs']);
    expect(holdAnswer.inSeconds, row['answer_s']);
  });

  test('is not ready without a program or a good check', () async {
    catchLog();
    final missing = _Rig(program: '/nonexistent/exercise_hold');
    expect(await missing.hold.ready(), isFalse);
    expect(missing.calls, isEmpty);
    expect(await _Rig(status: 1).hold.ready(), isFalse);
    expect(await (_Rig()..fails = true).hold.ready(), isFalse);
  });

  test('gives up on a check that does not answer', () async {
    final log = catchLog();
    final rig = _Rig(status: null);
    final ready = rig.hold.ready();
    await pumpEventQueue();
    final (delay, expire) = rig.timers.single;
    expect(delay, holdAnswer);
    expire();
    expect(await ready, isFalse);
    expect(rig.made.single.signals, [ProcessSignal.sigkill]);
    expect(log.single, contains('no answer'));
  });

  test('a check that answered is left alone by the timer', () async {
    catchLog();
    final rig = _Rig();
    expect(await rig.hold.ready(), isTrue);
    rig.timers.single.$2();
    expect(rig.made.single.signals, isEmpty);
  });

  test('times the answer with a timer by default', () async {
    catchLog();
    final program = '${tempHome().home}/exercise_hold';
    put(program, '');
    final rig = _Rig(program: program);
    final delays = <Duration>[];
    final ready = runZoned(
      () => ExerciseHold(program, starter: rig.start).ready(),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, delay, body) {
          delays.add(delay);
          return parent.createTimer(zone, Duration.zero, () {});
        },
      ),
    );
    expect(await ready, isTrue);
    expect(delays, [holdAnswer]);
  });

  test('a failed start marks it broken', () async {
    catchLog();
    final rig = _Rig()..fails = true;
    expect(await rig.hold.startTutor('/learn/a', null), isNull);
    rig.fails = false;
    expect(await rig.hold.ready(), isFalse);
    expect(rig.hold.active, isFalse);
  });

  test('a stop during the start releases the new process', () async {
    catchLog();
    final rig = _Rig()..gate = Completer<void>();
    final child = rig.hold.startTutor('/learn/a', (unit: 'u', review: true));
    await pumpEventQueue();
    rig.hold.stop();
    rig.gate!.complete();
    expect(await child, isNull);
    expect(rig.hold.task, isNull);
    expect(rig.hold.process, isNull);
    expect(rig.made.single.signals, [ProcessSignal.sigterm]);
  });

  test('sees its program end', () async {
    catchLog();
    final rig = _Rig();
    final child = await rig.hold.start('u');
    expect(rig.hold.active, isTrue);
    rig.made.single.exit.complete(1);
    await pumpEventQueue();
    expect(child!.poll(), 1);
    expect(rig.hold.active, isFalse);
    expect(rig.hold.hasTab, isFalse);
  });

  test('logs what the program says and a broken pipe', () async {
    final log = catchLog();
    final rig = _Rig(out: 'no window\n');
    await rig.hold.start('u');
    await pumpEventQueue();
    expect(log, ['exercise screen: no window']);
    rig.made.single.stdin.closed.completeError(const SocketException('pipe'));
    await pumpEventQueue();
    expect(log.last, contains('took no more input'));
  });
}
