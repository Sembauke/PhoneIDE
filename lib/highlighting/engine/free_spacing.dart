/// Oniguruma inline mode flags these six grammars rely on but Dart's
/// [RegExp] doesn't support directly: `(?i)` and `(?x)` as a whole-pattern
/// prefix (switching the rest of the pattern case-insensitive, or into
/// free-spacing layout, respectively -- HTML alone uses `(?i)` ~60 times
/// for case-insensitive tag names), and a couple of HTML patterns that
/// wrap their entire body in a scoped `(?ix:...)`. Dart only has the
/// *scoped* `(?i:...)` form (which it doesn't always honor, see
/// [_expandScopedIgnoreCase]), and nothing at all for free-spacing. Rather
/// than silently mis-parse `(?i)`/`(?x)` as literal characters (which is
/// what Dart's own error -- "Invalid group" -- means it would otherwise
/// do, since neither is one Dart recognizes), [normalizePattern] detects
/// all these shapes (and `(?xi)`, which CSS uses to ask for both) once, at
/// compile time, and resolves them into an ordinary pattern string plus a `caseSensitive` flag to compile it with.
///
/// Free-spacing mode (`(?x)`) itself means a pattern's insignificant
/// whitespace and `(?#...)`/`#...` comments, used purely to lay the regex
/// out readably across lines, don't count as literal characters to match;
/// [stripFreeSpacing] removes them, honoring escapes (`\ ` stays a literal
/// space) and character classes (`[a b]` keeps its literal space).
///
/// [normalizePattern] also downgrades two more Oniguruma-only constructs
/// none of these grammars can do without and Dart's [RegExp] can't parse at
/// all: atomic groups (`(?>...)`) and the one possessive quantifier in use
/// (`\s*+`) -- see [_stripAtomicGroups] and [_stripPossessiveQuantifier].
library;

class NormalizedPattern {
  const NormalizedPattern(
    this.source, {
    required this.caseSensitive,
    required this.unicode,
  });

  final String source;
  final bool caseSensitive;

  /// Whether [source] needs Dart's Unicode mode; see [_resolveUnicode].
  final bool unicode;
}

final _wholeWrappedIx = RegExp(r'^\(\?(?:ix|xi):([\s\S]*)\)$');
final _leadingFlags = RegExp(r'^\(\?([ix]+)\)');

/// Resolves a pattern's `(?i)`/`(?x)`/`(?ix:...)` usage, if any, into a
/// plain pattern plus the `caseSensitive` flag to compile it with. Also
/// strips Oniguruma's atomic group `(?>...)`, another construct Dart's
/// [RegExp] can't parse at all: an atomic group only changes backtracking
/// behavior (it forbids backtracking back into it once matched), never
/// which strings a pattern can match, so downgrading it to a plain
/// non-capturing group `(?:...)` is safe for a tokenizer that's only ever
/// looking for *whether* (and where) a pattern matches.
NormalizedPattern normalizePattern(String pattern) {
  final wrapped = _wholeWrappedIx.firstMatch(pattern);
  final flags = _leadingFlags.firstMatch(pattern);
  final String source;
  var caseSensitive = true;
  if (wrapped != null) {
    source = stripFreeSpacing(wrapped.group(1)!);
    caseSensitive = false;
  } else if (flags != null) {
    final body = pattern.substring(flags.end);
    source = flags[1]!.contains('x') ? stripFreeSpacing(body) : body;
    caseSensitive = !flags[1]!.contains('i');
  } else {
    source = pattern;
  }

  final stripped = _stripAtomicGroups(_resolveWordCharacters(
      _expandScopedIgnoreCase(_resolveInputStart(source))));
  final unicode = _unicodeConstruct.hasMatch(stripped);
  final resolved = unicode ? _resolveUnicode(stripped) : stripped;
  return NormalizedPattern(
    _resolveLineEnd(resolved),
    caseSensitive: caseSensitive,
    unicode: unicode,
  );
}

/// In Oniguruma `^` and `$` are always about lines, but the text here is a
/// single line and its line break. Dart's multi-line mode comes close, only it
/// also lets `^` match after that break, where no line follows. So patterns are
/// compiled without it, which leaves `^` right, and `$` is spelled out.
String _resolveLineEnd(String pattern) {
  if (!pattern.contains(r'$')) return pattern;
  final out = StringBuffer();
  var inClass = false;
  for (var i = 0; i < pattern.length; i++) {
    final char = pattern[i];
    if (char == '\\' && i + 1 < pattern.length) {
      out.write(char);
      out.write(pattern[++i]);
      continue;
    }
    if (char == '[') inClass = true;
    if (char == ']') inClass = false;
    out.write(char == r'$' && !inClass ? r'(?![^\r\n])' : char);
  }
  return out.toString();
}

final _escape = RegExp(r'\\[\s\S]');

/// Oniguruma's `\A` means the start of the document, which a tokenizer that
/// sees one line at a time can't tell from the start of a line. The one
/// pattern that uses it is CSS's `@charset`, which is only valid on the first
/// line anyway, so the start of any line stands in for it.
String _resolveInputStart(String pattern) => pattern.replaceAllMapped(
    _escape, (match) => match[0] == r'\A' ? '^' : match[0]!);

/// Spells out what a scoped `(?i:...)` group ignores: `(?i:to)` becomes
/// `(?:[tT][oO])`. Dart accepts the group, but matches it case-sensitively
/// when it holds alternatives and something follows it:
/// `(?i:arial|georgia)(?!-)` doesn't match `Arial`.
String _expandScopedIgnoreCase(String pattern) {
  if (!pattern.contains('(?i:')) return pattern;
  final out = StringBuffer();
  // For every open group, whether letters in it ignore case.
  final groups = <bool>[];
  var inClass = false;
  var i = 0;
  while (i < pattern.length) {
    final char = pattern[i];
    final ignoreCase = groups.isNotEmpty && groups.last;
    if (char == '\\') {
      final escape = _wholeEscape.matchAsPrefix(pattern, i)!.group(0)!;
      out.write(escape);
      i += escape.length;
      continue;
    }
    if (ignoreCase && _letter.hasMatch(char)) {
      final range = inClass ? _letterRange.matchAsPrefix(pattern, i) : null;
      final text = range?.group(0) ?? char;
      final both = '${text.toLowerCase()}${text.toUpperCase()}';
      out.write(inClass ? both : '[$both]');
      i += text.length;
      continue;
    }
    if (inClass) {
      if (char == ']') inClass = false;
    } else if (char == '[') {
      inClass = true;
    } else if (char == ')') {
      if (groups.isNotEmpty) groups.removeLast();
    } else if (char == '(') {
      if (pattern.startsWith('(?i:', i)) {
        groups.add(true);
        out.write('(?:');
        i += 4;
        continue;
      }
      groups.add(ignoreCase);
    }
    out.write(char);
    i++;
  }
  return out.toString();
}

final _wholeEscape = RegExp(
    r'\\(?:[pPx]\{[^}]*\}|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|[\s\S]|$)');
final _letter = RegExp('[a-zA-Z]');
final _letterRange = RegExp('[a-z]-[a-z]|[A-Z]-[A-Z]');

final _unicodeConstruct = RegExp(r'\\[pP]\{|\\x\{');

/// Rewrites a pattern that uses `\p{...}` or `\x{...}` for Dart's Unicode
/// mode, the only mode that understands either. Outside it, `[\p{L}_]` is
/// silently read as the literal characters `p`, `{`, `L`, `}` and `_`, so an
/// identifier rule compiles but matches almost no identifiers.
///
/// Unicode mode spells a code point `\u{...}`, and rejects an escape of any
/// character that didn't need one (`\"`), so those lose their backslash.
String _resolveUnicode(String pattern) {
  final out = StringBuffer();
  var inClass = false;
  for (var i = 0; i < pattern.length; i++) {
    final char = pattern[i];
    if (char != '\\' || i + 1 == pattern.length) {
      if (char == '[') inClass = true;
      if (char == ']') inClass = false;
      out.write(char);
      continue;
    }
    final escaped = pattern[++i];
    if (escaped == 'x' && pattern.startsWith('{', i + 1)) {
      out.write(r'\u');
    } else if (_meaningfulEscape.hasMatch(escaped) ||
        (inClass && escaped == '-')) {
      out.write('\\$escaped');
    } else {
      out.write(escaped);
    }
  }
  return out.toString();
}

final _meaningfulEscape = RegExp(r'[A-Za-z0-9^$\\.*+?()\[\]{}|/]');

String _stripAtomicGroups(String pattern) =>
    _resolvePosixClasses(_stripPossessiveQuantifier(pattern.replaceAll('(?>', '(?:')));

/// Oniguruma's POSIX bracket expressions (`[:alnum:]` and friends), always
/// written nested inside a character class like `[_$[:alnum:]]`. Dart's
/// [RegExp] has no notion of these at all -- it just sees an unsupported
/// second `[` starting inside the first -- so each is replaced with the
/// ranges it stands for, which composes the same way a nested
/// class would (TypeScript and TSX alone use this well over 800 times, in
/// virtually every identifier-matching rule).
///
/// Letters aren't only ASCII ones, or `café` would be read as `caf` and an
/// unknown character. [_otherLetters] is every letter outside ASCII, give or
/// take some rare punctuation within the scripts it spans: listing each range
/// of `\p{Alphabetic}` would take hundreds, in every one of those patterns.
const _otherLetters = r'\xAA\xB5\xBA\xC0-\xD6\xD8-\xF6\xF8-\u1FFF'
    r'\u2C00-\u2DFF\u3005-\u3007\u3041-\uD7FF\uF900-\uFDFF\uFE70-\uFEFC'
    r'\uFF21-\uFF3A\uFF41-\uFF5A\uFF66-\uFFDC';

const _posixClasses = {
  'alnum': 'a-zA-Z0-9$_otherLetters',
  'alpha': 'a-zA-Z$_otherLetters',
  'digit': '0-9',
  'upper': r'A-Z\xC0-\xD6\xD8-\xDE\u0391-\u03A9\u0400-\u042F',
  'lower': r'a-z\xDF-\xF6\xF8-\xFF\u03B1-\u03C9\u0430-\u045F',
  'word': 'a-zA-Z0-9_$_otherLetters',
};

/// In Oniguruma `\w` and `\b` know every letter too, but in Dart's [RegExp]
/// only ASCII ones, so both are spelled out. A pattern that uses `[:alnum:]`
/// checks its own boundaries (`(?<![_$[:alnum:]])`), as all of JavaScript's and
/// TypeScript's do, so its `\b`s, hundreds of them, can stay the faster kind.
String _resolveWordCharacters(String pattern) {
  if (!pattern.contains(_wordEscape)) return pattern;
  final checksBoundaries = pattern.contains('[:alnum:]');
  final out = StringBuffer();
  var inClass = false;
  var i = 0;
  while (i < pattern.length) {
    if (inClass && pattern.startsWith('[:', i)) {
      final end = pattern.indexOf(':]', i) + 2;
      out.write(pattern.substring(i, end));
      i = end;
      continue;
    }
    final char = pattern[i];
    if (char != '\\' || i + 1 == pattern.length) {
      if (char == '[') inClass = true;
      if (char == ']') inClass = false;
      out.write(char);
      i++;
      continue;
    }
    final escape = pattern.substring(i, i + 2);
    i += 2;
    out.write(switch (escape) {
      // Last in the class if a `-` follows, which would otherwise read as a
      // range from the last letter.
      r'\w' when inClass => pattern.startsWith('-', i)
          ? '$_otherLetters\\w'
          : '\\w$_otherLetters',
      r'\w' => _word,
      r'\W' when !inClass => '[^\\w$_otherLetters]',
      r'\b' when !inClass && !checksBoundaries =>
        '(?:(?<=$_word)(?!$_word)|(?<!$_word)(?=$_word))',
      _ => escape,
    });
  }
  return out.toString();
}

final _wordEscape = RegExp(r'\\[wWb]');
const _word = '[\\w$_otherLetters]';

String _resolvePosixClasses(String pattern) {
  if (!pattern.contains('[:')) return pattern;
  var result = pattern;
  for (final entry in _posixClasses.entries) {
    result = result.replaceAll('[:${entry.key}:]', entry.value);
  }
  return result;
}

/// The only possessive quantifier these six grammars use is `\s*+` (HTML's
/// per-attribute scanner, and one Python docstring pattern), another
/// Oniguruma-only construct Dart's [RegExp] can't parse. Like an atomic
/// group, possessiveness only forbids backtracking into the quantifier; for
/// `\s*` specifically, backtracking into it can never change whether an
/// enclosing match succeeds (whatever follows `\s*` never itself matches
/// whitespace in these patterns, so giving back a whitespace character
/// never helps), so a plain `\s*` behaves identically here.
String _stripPossessiveQuantifier(String pattern) => pattern.replaceAll(r'\s*+', r'\s*');

/// Removes insignificant whitespace and `(?#...)`/`#...` comments from a
/// free-spacing pattern [body] (already past any `(?x)` marker), honoring
/// escapes and character classes as described on this library.
String stripFreeSpacing(String body) {
  final out = StringBuffer();
  var inClass = false;
  var i = 0;

  while (i < body.length) {
    final char = body[i];

    if (char == '\\' && i + 1 < body.length) {
      out.write(char);
      out.write(body[i + 1]);
      i += 2;
      continue;
    }

    if (inClass) {
      // A POSIX bracket expression (`[:alnum:]`) nests a `[...]`of its own
      // inside the enclosing class; copy it as one unit rather than letting
      // its own `]` look like the enclosing class's closing bracket.
      if (char == '[' && body.startsWith('[:', i)) {
        final close = body.indexOf(':]', i + 2);
        final end = close == -1 ? body.length : close + 2;
        out.write(body.substring(i, end));
        i = end;
        continue;
      }
      out.write(char);
      if (char == ']') inClass = false;
      i++;
      continue;
    }

    if (char == '[') {
      inClass = true;
      out.write(char);
      i++;
      continue;
    }

    if (char == '#') {
      final nextLine = body.indexOf('\n', i);
      i = nextLine == -1 ? body.length : nextLine;
      continue;
    }

    // A handful of TypeScript/TSX patterns re-assert `(?x)` partway through
    // an alternation (apparently copy-pasted from a shared snippet); since
    // the whole pattern is already being read in free-spacing mode, a later
    // one is a no-op and is dropped rather than left as literal, uncompiled
    // text (none of these patterns ever turn free-spacing back off).
    if (body.startsWith('(?x)', i)) {
      i += 4;
      continue;
    }

    if (char == '(' && body.startsWith('(?#', i)) {
      final close = body.indexOf(')', i);
      i = close == -1 ? body.length : close + 1;
      continue;
    }

    if (char == ' ' || char == '\t' || char == '\n' || char == '\r') {
      i++;
      continue;
    }

    out.write(char);
    i++;
  }

  return out.toString();
}
