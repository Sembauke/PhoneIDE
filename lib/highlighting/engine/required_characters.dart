/// Finds out which characters a pattern can't match without, so that it isn't
/// searched for on a line that doesn't have them.
///
/// The TypeScript grammars try more than a hundred patterns on most lines, and
/// the slowest of those look for things like the `<` of type arguments, which
/// few lines have. Skipping them halves the time that highlighting takes.
library;

/// A set of the characters from the space to the end of ASCII. Others are never
/// in it. It has a bit for each, 32 to a number because the web has no more.
class CharacterSet {
  const CharacterSet._(this._signs, this._capitals, this._small);

  factory CharacterSet.of(String text) {
    var signs = 0, capitals = 0, small = 0;
    for (var i = 0; i < text.length; i++) {
      final char = text.codeUnitAt(i);
      final bit = 1 << (char & 31);
      switch (char >> 5) {
        case 1:
          signs |= bit;
        case 2:
          capitals |= bit;
        case 3:
          small |= bit;
      }
    }
    return CharacterSet._(signs, capitals, small);
  }

  static const empty = CharacterSet._(0, 0, 0);

  final int _signs; // and digits
  final int _capitals;
  final int _small;

  bool containsAll(CharacterSet other) =>
      _signs & other._signs == other._signs &&
      _capitals & other._capitals == other._capitals &&
      _small & other._small == other._small;

  CharacterSet union(CharacterSet other) => CharacterSet._(_signs | other._signs,
      _capitals | other._capitals, _small | other._small);

  CharacterSet intersection(CharacterSet other) => CharacterSet._(
      _signs & other._signs,
      _capitals & other._capitals,
      _small & other._small);
}

/// The characters that are in every text [regex] matches, or right around the
/// match where it looks ahead or behind. There can be more than these: what
/// isn't easy to tell is left out.
CharacterSet requiredCharacters(RegExp regex) {
  final reader = _Reader(regex.pattern, regex.isCaseSensitive);
  final result = reader.alternatives();
  return reader.isAtEnd ? result : CharacterSet.empty;
}

final _asciiLetter = RegExp('[a-zA-Z]');
final _letterOrDigit = RegExp('[a-zA-Z0-9]');
final _counted = RegExp(r'\{(\d+)(?:,\d*)?\}');

/// What an escaped letter or digit has after it: `\x41`, `\u0041`, `\u{41}`,
/// `\p{L}`, `\k<name>`, `\cA` or `\12`.
final _escape = RegExp(r'x..|u\{[^}]*\}|u....|[pP]\{[^}]*\}|k<[^>]*>|c.|\d+|.');

/// Reads a pattern that is known to be valid.
class _Reader {
  _Reader(this.pattern, this.isCaseSensitive);

  final String pattern;
  final bool isCaseSensitive;
  int _at = 0;

  bool get isAtEnd => _at >= pattern.length;

  bool _take(String text) {
    if (!pattern.startsWith(text, _at)) return false;
    _at += text.length;
    return true;
  }

  /// What all of the alternatives need, up to the end of the group.
  CharacterSet alternatives() {
    var result = _sequence();
    while (_take('|')) {
      result = result.intersection(_sequence());
    }
    return result;
  }

  CharacterSet _sequence() {
    var result = CharacterSet.empty;
    while (!isAtEnd && pattern[_at] != '|' && pattern[_at] != ')') {
      final part = _part();
      if (!_isOptional()) result = result.union(part);
    }
    return result;
  }

  CharacterSet _part() {
    if (_take('(')) return _group();
    if (_take('[')) {
      while (!_take(']')) {
        _at += pattern[_at] == r'\' ? 2 : 1;
      }
      return CharacterSet.empty;
    }
    if (_take(r'\')) {
      if (_letterOrDigit.matchAsPrefix(pattern, _at) == null) return _literal();
      _at = _escape.matchAsPrefix(pattern, _at)!.end;
      return CharacterSet.empty;
    }
    if (_take('.') || _take('^') || _take(r'$')) return CharacterSet.empty;
    return _literal();
  }

  CharacterSet _literal() {
    final char = pattern[_at++];
    return !isCaseSensitive && _asciiLetter.hasMatch(char)
        ? CharacterSet.empty
        : CharacterSet.of(char);
  }

  CharacterSet _group() {
    final isNegative = _take('?!') || _take('?<!');
    if (!isNegative && !_take('?:') && !_take('?=') && !_take('?<=')) {
      if (_take('?<')) _at = pattern.indexOf('>', _at) + 1;
    }
    final inside = alternatives();
    _take(')');
    return isNegative ? CharacterSet.empty : inside;
  }

  /// Reads what says how often the part before it comes, and returns whether
  /// that can be never.
  bool _isOptional() {
    var result = _take('*') || _take('?');
    if (!result && !_take('+')) {
      final counted = _counted.matchAsPrefix(pattern, _at);
      if (counted == null) return false;
      _at = counted.end;
      result = int.parse(counted[1]!) == 0;
    }
    _take('?');
    return result;
  }
}
