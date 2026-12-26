import 'package:leetcode_guard/guard/view_data.dart';
import 'package:leetcode_guard/guard/view_wire.dart';
import 'package:leetcode_guard/src/model/json_read.dart';

/// `status.lock`: whether today is unpaid, and the PC window's own screen.
class LockData {
  /// Reads the section; [view] is null from a PC that does not send one.
  new fromJson(Json json)
    : unpaid = readBool(json['unpaid']),
      view = viewFromJson(json['view']);

  /// Today still needs credits.
  final bool? unpaid;

  /// What the lock window shows.
  final ViewModel? view;
}
