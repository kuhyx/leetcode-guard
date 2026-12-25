/// Where the dots of the study strip go (`_strip_dots.py`): filled for credits
/// earned, hollow for credits owed. A dot is never cut and never left out.
library;

import 'dart:math';
import 'dart:ui' show Offset;

const _biggest = 26;
const _smallest = 8;
const _margin = 12;
const _pad = 2;

/// The height the rows may take before the dots get smaller.
const _budget = 100;

/// The height while a check mark takes the place of the dots.
const checkHeight = 28.0;

/// The dots: `spots` are their top left corners, `filled` of them filled.
typedef DotGrid = ({int diameter, List<Offset> spots, int filled, int height});

int _gap(int diameter) => max(4, diameter ~/ 2);

int _perRow(int diameter, int width) {
  final gap = _gap(diameter);
  return max(1, (width - 2 * _margin + gap) ~/ (diameter + gap));
}

int _rowsHeight(int total, int diameter, int width) {
  final rows = (total / _perRow(diameter, width)).ceil();
  return rows * (diameter + _gap(diameter)) - _gap(diameter);
}

/// [filled] filled dots, then [hollow] hollow ones, in [width] pixels.
DotGrid dotGrid(int filled, int hollow, {required int width}) {
  final total = filled + hollow;
  if (total <= 0) return (diameter: 0, spots: const [], filled: 0, height: 0);
  var diameter = _biggest;
  while (diameter > _smallest &&
      _rowsHeight(total, diameter, width) > _budget) {
    diameter--;
  }
  final step = diameter + _gap(diameter);
  final columns = _perRow(diameter, width);
  // A full row is centred; a short last row starts at the same left edge.
  final left = (width - (min(columns, total) * step - _gap(diameter))) ~/ 2;
  return (
    diameter: diameter,
    spots: [
      for (var i = 0; i < total; i++)
        Offset(
          (left + i % columns * step).toDouble(),
          (_pad + i ~/ columns * step).toDouble(),
        ),
    ],
    filled: filled,
    height: _rowsHeight(total, diameter, width) + 2 * _pad,
  );
}
