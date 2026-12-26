import 'dart:async';
import 'dart:io';

import 'package:leetcode_guard/guard/program_end.dart';
import 'package:test/test.dart';

/// An output whose writes fail with [error], as stdout does.
class _Broken implements StreamConsumer<List<int>> {
  new(this.error);

  final Exception error;

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.first;
    throw error;
  }

  @override
  Future<void> close() async {}
}

FileSystemException _write(int code, [String path = '']) =>
    FileSystemException('writeFrom failed', path, OSError('', code));

void main() {
  test('only a broken pipe of the output itself is a reader that has gone', () {
    expect(readerGone(_write(32)), isTrue);
    expect(readerGone(_write(28)), isFalse);
    expect(readerGone(_write(32, '/tmp/fifo')), isFalse);
    expect(
      readerGone(const SocketException('', osError: OSError('', 32))),
      isFalse,
    );
    expect(readerGone(StateError('no')), isFalse);
  });

  for (final (name, wait) in [
    ('while it is written', Duration.zero),
    ('before the end', const Duration(milliseconds: 20)),
  ]) {
    test('a reader that went $name does not hold the end', () async {
      final said = <Object>[];
      final uncaught = <Object>[];
      await runZonedGuarded(() async {
        final output = IOSink(_Broken(_write(32)))..writeln('text');
        await Future<void>.delayed(wait);
        output.writeln('more');
        await drained(
          output,
          failed: (error, _) => said.add(error),
        ).timeout(const Duration(seconds: 2));
      }, (error, _) => uncaught.add(error));
      expect(said, isEmpty);
      expect(uncaught.where((error) => !readerGone(error)), isEmpty);
    });
  }

  test('a full disk is told', () async {
    final said = <Object>[];
    final output = IOSink(_Broken(_write(28)))..writeln('text');
    await drained(output, failed: (error, _) => said.add(error));
    expect(said, [isA<FileSystemException>()]);
  });

  test('ends with the code of the run', () async {
    final codes = <int>[];
    await endProgram(3, failed: Error.throwWithStackTrace, end: codes.add);
    expect(codes, [3]);
  });
}
