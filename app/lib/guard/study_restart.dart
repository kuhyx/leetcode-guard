/// Study mode survives a restart of the lock process (`_study_restart.py`).
///
/// The memory is one file under `$XDG_RUNTIME_DIR` holding the day. It is
/// never ledger state: a reboot or logout clears it, and it only chooses
/// between two states the lock can already be in. Every doubt reads as "no", so
/// the lock comes back locked.
library;

import 'dart:convert';
import 'dart:io';

import 'package:leetcode_guard/guard/day_cost.dart';
import 'package:leetcode_guard/guard/ledger.dart';
import 'package:leetcode_guard/guard/signed_json.dart';

/// The marker that study mode is running.
class StudyMarker {
  /// Found by `XDG_RUNTIME_DIR` of [environment], read at each call.
  new([Map<String, String>? environment]) : _environment = environment;

  final Map<String, String>? _environment;

  /// Null without an absolute runtime folder: nowhere is safe to remember.
  String? get path {
    final base = (_environment ?? Platform.environment)['XDG_RUNTIME_DIR'];
    if (base == null || !base.startsWith('/')) return null;
    return '$base/leetcode-guard/study.json';
  }

  /// Records that study mode runs on [day]. False costs only the resume after
  /// a restart.
  bool write(Day day) {
    final marker = path;
    if (marker == null) {
      guardLog('no usable XDG_RUNTIME_DIR; a restart will come back locked');
      return false;
    }
    try {
      final temp = File(marker.replaceFirst(RegExp(r'\.json$'), '.tmp'));
      temp.parent.createSync(recursive: true);
      temp
        ..writeAsStringSync(plainJson({'day': day.key}))
        ..renameSync(marker);
    } on FileSystemException catch (error) {
      guardLog('could not write the study marker: $error');
      return false;
    }
    return true;
  }

  /// Forgets that study mode was running.
  void clear() {
    final marker = path;
    if (marker == null) return;
    try {
      File(marker).deleteSync();
    } on PathNotFoundException {
      return;
    } on FileSystemException catch (error) {
      guardLog('could not remove the study marker: $error');
    }
  }

  /// Whether study mode was running on [day] when the last process stopped.
  bool read(Day day) {
    final marker = path;
    if (marker == null) {
      guardLog('no usable XDG_RUNTIME_DIR; coming back locked');
      return false;
    }
    if (FileSystemEntity.typeSync(marker) == FileSystemEntityType.notFound) {
      return false;
    }
    final Object? data;
    try {
      data = jsonDecode(File(marker).readAsStringSync());
    } on Exception catch (error) {
      guardLog('unreadable study marker; coming back locked: $error');
      return false;
    }
    if (data case {'day': final String found} when found == day.key) {
      return true;
    }
    guardLog('study marker is not for ${day.key}; coming back locked');
    return false;
  }
}
