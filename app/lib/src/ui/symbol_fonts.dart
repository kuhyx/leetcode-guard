/// The fonts the app's symbols are drawn with.
///
/// Flutter web fetches a font for a character the page's font lacks. The
/// desktop window resolves loopback only, so that character became an empty
/// box (2027-01-02). These ship with the app and cover every symbol.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Asked in this order for what the text's own font lacks.
const kSymbolFonts = [
  'DejaVuSansMono',
  'NotoSansSymbols2',
  'DejaVuSansSymbols',
];

/// [base] with [kSymbolFonts] behind the font of every text and component.
ThemeData withSymbolFonts(ThemeData base) => withAppComponents(
  base.copyWith(
    textTheme: base.textTheme.apply(fontFamilyFallback: kSymbolFonts),
    primaryTextTheme: base.primaryTextTheme.apply(
      fontFamilyFallback: kSymbolFonts,
    ),
  ),
);
