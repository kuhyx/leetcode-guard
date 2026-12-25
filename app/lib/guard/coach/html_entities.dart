/// The character references of a LeetCode statement (`html.unescape`).
///
/// Named ones are those of HTML 4, and the names of ASCII signs and arrows
/// that newer pages use. Python knows some 1900 more, which no statement has;
/// such a name stays as it is written.
library;

/// The names of U+00A0 to U+00FF, in order. These may lack the semicolon.
const _latin =
    'nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy '
    'reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm '
    'raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring '
    'AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH '
    'Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc '
    'Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig '
    'ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde '
    'ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml '
    'yacute thorn yuml';

/// Every other name with its code point.
const _others =
    'OElig:152 oelig:153 Scaron:160 scaron:161 Yuml:178 fnof:192 circ:2c6 '
    'tilde:2dc Alpha:391 Beta:392 Gamma:393 Delta:394 Epsilon:395 Zeta:396 '
    'Eta:397 Theta:398 Iota:399 Kappa:39a Lambda:39b Mu:39c Nu:39d Xi:39e '
    'Omicron:39f Pi:3a0 Rho:3a1 Sigma:3a3 Tau:3a4 Upsilon:3a5 Phi:3a6 Chi:3a7 '
    'Psi:3a8 Omega:3a9 alpha:3b1 beta:3b2 gamma:3b3 delta:3b4 epsilon:3b5 '
    'zeta:3b6 eta:3b7 theta:3b8 iota:3b9 kappa:3ba lambda:3bb mu:3bc nu:3bd '
    'xi:3be omicron:3bf pi:3c0 rho:3c1 sigmaf:3c2 sigma:3c3 tau:3c4 '
    'upsilon:3c5 phi:3c6 chi:3c7 psi:3c8 omega:3c9 thetasym:3d1 upsih:3d2 '
    'piv:3d6 ensp:2002 emsp:2003 thinsp:2009 zwnj:200c zwj:200d lrm:200e '
    'rlm:200f ndash:2013 mdash:2014 lsquo:2018 rsquo:2019 sbquo:201a '
    'ldquo:201c rdquo:201d bdquo:201e dagger:2020 Dagger:2021 bull:2022 '
    'hellip:2026 permil:2030 prime:2032 Prime:2033 lsaquo:2039 rsaquo:203a '
    'oline:203e frasl:2044 euro:20ac image:2111 weierp:2118 real:211c '
    'trade:2122 alefsym:2135 larr:2190 uarr:2191 rarr:2192 darr:2193 '
    'harr:2194 crarr:21b5 lArr:21d0 uArr:21d1 rArr:21d2 dArr:21d3 hArr:21d4 '
    'forall:2200 part:2202 exist:2203 empty:2205 nabla:2207 isin:2208 '
    'notin:2209 ni:220b prod:220f sum:2211 minus:2212 lowast:2217 radic:221a '
    'prop:221d infin:221e ang:2220 and:2227 or:2228 cap:2229 cup:222a '
    'int:222b there4:2234 sim:223c cong:2245 asymp:2248 ne:2260 equiv:2261 '
    'le:2264 ge:2265 sub:2282 sup:2283 nsub:2284 sube:2286 supe:2287 '
    'oplus:2295 otimes:2297 perp:22a5 sdot:22c5 lceil:2308 rceil:2309 '
    'lfloor:230a rfloor:230b lang:2329 rang:232a loz:25ca spades:2660 '
    'clubs:2663 hearts:2665 diams:2666 apos:27 lbrace:7b rbrace:7d lcub:7b '
    'rcub:7d lbrack:5b rbrack:5d lsqb:5b rsqb:5d lpar:28 rpar:29 plus:2b '
    'equals:3d colon:3a semi:3b comma:2c period:2e excl:21 quest:3f num:23 '
    'dollar:24 percnt:25 ast:2a midast:2a sol:2f bsol:5c lowbar:5f Hat:5e '
    'grave:60 vert:7c verbar:7c commat:40 Tab:9 NewLine:a NonBreakingSpace:a0 '
    'leq:2264 geq:2265 GreaterEqual:2265 NotEqual:2260 Leftarrow:21d0 '
    'Rightarrow:21d2 leftarrow:2190 rightarrow:2192 longrightarrow:27f6 '
    'longleftarrow:27f5 ell:2113 infintie:29dd approx:2248 isinv:2208 in:2208 '
    'emptyset:2205 varnothing:2205 setminus:2216 odot:2299 nmid:2224 mid:2223 '
    'parallel:2225 hyphen:2010 dash:2010 half:bd frac13:2153 frac23:2154 '
    'square:25a1 check:2713 cross:2717 bigstar:2605 starf:2605 star:2606 '
    'varepsilon:3f5 vartheta:3d1';

/// What browsers read for `&#128;` to `&#159;`: the signs of Windows.
const _windows =
    '20ac 81 201a 192 201e 2026 2020 2021 2c6 2030 160 2039 152 8d 17d 8f 90 '
    '2018 2019 201c 201d 2022 2013 2014 2dc 2122 161 203a 153 9d 17e 178';

/// The names that need no semicolon, for old pages' sake.
final Map<String, String> _short = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'AMP': '&',
  'LT': '<',
  'GT': '>',
  'QUOT': '"',
  'COPY': '\u00a9',
  'REG': '\u00ae',
  for (final (index, name) in _latin.split(' ').indexed)
    name: String.fromCharCode(0xa0 + index),
};

final Map<String, String> _long = {
  for (final pair in _others.split(' '))
    pair.split(':').first: String.fromCharCode(
      int.parse(pair.split(':').last, radix: 16),
    ),
};

final List<int> _windowsSigns = [
  for (final hex in _windows.split(' ')) int.parse(hex, radix: 16),
];

final _reference = RegExp(
  r'&(?:#([0-9]+);?|#[xX]([0-9a-fA-F]+);?|([^\t\n\f <&#;]{1,32};?))',
  unicode: true,
);

String _byName(String written) {
  if (written.endsWith(';')) {
    final name = written.substring(0, written.length - 1);
    if (_short[name] ?? _long[name] case final text?) return text;
  }
  // The longest name wins: `&notit;` is a not sign and `it;`.
  for (var end = written.length; end > 1; end--) {
    if (_short[written.substring(0, end)] case final text?) {
      return '$text${written.substring(end)}';
    }
  }
  return '&$written';
}

String _byNumber(int? code) => switch (code) {
  0 || null || >= 0xd800 && <= 0xdfff || > 0x10ffff => '\ufffd',
  13 => '\r',
  >= 0x80 && < 0xa0 => String.fromCharCode(_windowsSigns[code - 0x80]),
  // Codes that are no characters vanish.
  < 9 || 11 || > 13 && < 32 || 127 || >= 0xfdd0 && <= 0xfdef => '',
  _ when code & 0xfffe == 0xfffe => '',
  _ => String.fromCharCode(code),
};

/// [text] with its character references read.
String unescapeHtml(String text) => text.replaceAllMapped(
  _reference,
  (match) => switch ((match[1], match[2], match[3])) {
    (final decimal?, _, _) => _byNumber(int.tryParse(decimal)),
    (_, final hex?, _) => _byNumber(int.tryParse(hex, radix: 16)),
    (_, _, final name) => _byName(name!),
  },
);
