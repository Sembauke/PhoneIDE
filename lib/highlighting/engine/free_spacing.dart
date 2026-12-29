/// Oniguruma inline mode flags these six grammars rely on but Dart's
/// [RegExp] doesn't support directly: `(?i)` and `(?x)` as a whole-pattern
/// prefix (switching the rest of the pattern case-insensitive, or into
/// free-spacing layout, respectively -- HTML alone uses `(?i)` ~60 times
/// for case-insensitive tag names), and a couple of HTML patterns that
/// wrap their entire body in a scoped `(?ix:...)`. Dart only has the
/// *scoped* `(?i:...)` form, and nothing at all for free-spacing. Rather
/// than silently mis-parse `(?i)`/`(?x)` as literal characters (which is
/// what Dart's own error -- "Invalid group" -- means it would otherwise
/// do, since neither is one Dart recognizes), [normalizePattern] detects
/// all three shapes once, at compile time, and resolves them into an
/// ordinary pattern string plus a `caseSensitive` flag to compile it with.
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
  final String source;
  var caseSensitive = true;
  if (wrapped != null) {
    source = stripFreeSpacing(wrapped.group(1)!);
    caseSensitive = false;
  } else if (pattern.startsWith('(?i)')) {
    source = pattern.substring(4);
    caseSensitive = false;
  } else if (pattern.startsWith('(?x)')) {
    source = stripFreeSpacing(pattern.substring(4));
  } else {
    source = pattern;
  }

  final stripped = _stripAtomicGroups(source);
  final unicode = _unicodeConstruct.hasMatch(stripped);
  return NormalizedPattern(
    unicode ? _resolveUnicode(stripped) : stripped,
    caseSensitive: caseSensitive,
    unicode: unicode,
  );
}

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
/// plain ASCII range it stands for, which composes the same way a nested
/// class would (TypeScript and TSX alone use this well over 800 times, in
/// virtually every identifier-matching rule).
const _posixClasses = {
  'alnum': 'a-zA-Z0-9',
  'alpha': 'a-zA-Z',
  'digit': '0-9',
  'upper': 'A-Z',
  'lower': 'a-z',
  'word': r'a-zA-Z0-9_',
};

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
