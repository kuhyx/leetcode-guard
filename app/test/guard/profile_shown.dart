import 'package:leetcode_guard/guard/profile.dart';

/// A map as `dart_parity_net2.py` writes it: in order.
List<List<Object>>? pairs(Map<String, int>? counts) => counts == null
    ? null
    : [
        for (final MapEntry(:key, :value) in counts.entries) [key, value],
      ];

/// A profile as `dart_parity_net2.py` writes it.
Map<String, Object?>? shown(Profile? found) => found == null
    ? null
    : {
        'solved': pairs(found.solved),
        'total': pairs(found.total),
        'calendar': pairs(found.calendar),
        'acceptance': found.acceptanceRate,
        'fetchedAt': found.fetchedAt,
        'credits': found.creditCount,
      };
