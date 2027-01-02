import 'dart:io';
import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leetcode_guard/src/ui/symbol_fonts.dart';

/// The characters of the font [path], from the format 4 table in its `cmap`.
Set<int> _characters(String path) {
  final data = ByteData.sublistView(File(path).readAsBytesSync());
  final tables = [for (var i = 0; i < data.getUint16(4); i++) 12 + 16 * i];
  final cmap = data.getUint32(
    tables.firstWhere((at) => data.getUint32(at) == 0x636d6170) + 8,
  );
  final table = [
    for (var i = 0; i < data.getUint16(cmap + 2); i++)
      cmap + data.getUint32(cmap + 4 + 8 * i + 4),
  ].firstWhere((at) => data.getUint16(at) == 4);
  final twice = data.getUint16(table + 6);
  return {
    for (var i = 0; i < twice; i += 2)
      for (
        var code = data.getUint16(table + 16 + twice + i);
        code <= data.getUint16(table + 14 + i) && code != 0xffff;
        code++
      )
        code,
  };
}

void main() {
  test('every symbol in the screens and the glyphs is in a shipped font', () {
    final shipped = {
      ..._characters('assets/fonts/DejaVuSansMono.ttf'),
      ..._characters('assets/fonts/NotoSansSymbols2-subset.ttf'),
      ..._characters('assets/fonts/DejaVuSans-subset.ttf'),
    };
    final sources = [
      File('lib/guard/glyphs.dart'),
      for (final folder in ['lib/src/ui', 'lib/site', 'lib/lock'])
        ...Directory(folder).listSync(recursive: true).whereType<File>(),
    ];
    final missing = {
      for (final source in sources)
        for (final line in source.readAsLinesSync())
          if (!line.trimLeft().startsWith('//'))
            for (final rune in line.runes)
              if (rune > 0x17f && !shipped.contains(rune))
                '${String.fromCharCode(rune)} in ${source.path}',
    };
    expect(missing, isEmpty);
  });

  test('both themes fall back to the shipped fonts', () {
    for (final plain in [buildLightTheme(), buildDarkTheme()]) {
      final theme = withSymbolFonts(plain);
      final shown = theme.textTheme;
      for (final style in [
        shown.bodyMedium,
        shown.titleMedium,
        shown.labelSmall,
        theme.tooltipTheme.textStyle,
      ]) {
        expect(style?.fontFamilyFallback, kSymbolFonts);
      }
      expect(theme.colorScheme, plain.colorScheme);
    }
  });
}
