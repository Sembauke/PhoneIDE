part of 'suggestions.dart';

/// Only code that closes something, until the end of the line.
final _onlyClosers =
    RegExp(r'''^(?:[\s)\]}>"'`;,:]|/>|</[\w.:-]*>|/[a-z]*(?!.*/))*$''');
final _tagThatCloses = RegExp(r'^</[\w.:-]*>');
final _closingRow = RegExp(r'^\s*(?:[)\]}]+|</[\w.:-]+>)[)\];,]*\s*$');
final _endOfStatement = RegExp(r'^[;,:](?=[\s)\]};,]*$)');
final _regexFlags = RegExp(r'^/[a-z]*');

/// The end of a value, and not of something that has to go on.
final _endOfValue =
    RegExp(r'''(?:[\p{L}\p{N}_$)\]}"'`%/]|\+\+|--)$''', unicode: true);
final _goesOn = RegExp(r'(?:^|[^\w$.])(?:new|return|typeof|await|delete|void|in'
    r'|of|instanceof|case|throw|yield|extends|not|and|or|is|if|else|for|while'
    r'|lambda|import|from|as|let|const|var|async|function|class|def)$');
final _header =
    RegExp(r'^\s*(?:\}\s*)?(?:else\s+)?(?:if|for|while|switch)\b.*\)$');

/// Goes past the code that closes what the cursor is in: a bracket, a quote or
/// a tag. Typing these takes long on a phone, and so does tapping behind them.
extension _Steps on _Suggester {
  Suggestion? step() {
    if (before.trim().isEmpty || !_onlyClosers.hasMatch(after)) return null;
    final scopes = _scopesAt(tokens[line], column - 1);
    if (_hasScope(scopes, 'comment')) return null;
    if (after.trim().isEmpty) return _pastNextRow(scopes);

    final space = after.length - after.trimLeft().length;
    final rest = after.substring(space);
    final next = _scopesAt(tokens[line], column + space);
    if (_hasScope(next, 'comment')) return null;
    if (_isQuote(next, '.end')) {
      // In a string, a space is text.
      if (space > 0 || _isQuote(scopes, '.begin')) return null;
      if (_hasScope(next, 'string.regexp')) {
        return _past(0, _regexFlags.stringMatch(rest)!);
      }
      final end = tokens[line].firstWhere((token) => token.end > column).end;
      return Suggestion.past(lines[line].substring(column, end));
    }
    if (_hasScope(next, 'punctuation.definition.tag.begin')) {
      final tag = _tagThatCloses.firstMatch(rest)?[0];
      return tag == null || _tagsUntil(line, column).last != null
          ? null
          : _past(space, tag);
    }
    if (_endsBlock(rest) && _isCode(next)) return _past(space, '}');
    if (!_endsValue(scopes) || before.endsWith(' ')) return null;
    if (_hasScope(next, 'punctuation.definition.tag.end')) {
      return _past(space, rest.startsWith('/>') ? '/>' : '>');
    }
    if (!_isCode(next)) return null;
    if (_endOfStatement.hasMatch(rest)) return _past(space, rest[0]);
    if (!')]}'.contains(rest[0]) &&
        !_hasScope(next, 'punctuation.definition.typeparameters.end')) {
      return null;
    }
    // What ends the statement comes along.
    return _past(
        space,
        _endOfStatement.hasMatch(rest.substring(1))
            ? rest.substring(0, 2)
            : rest[0]);
  }

  /// Whether [closing] ends the block that the statement before it is in.
  bool _endsBlock(String closing) =>
      closing.startsWith('}') && before.trimRight().endsWith(';');

  Suggestion _past(int space, String code) =>
      Suggestion.past(after.substring(0, space) + code);

  /// The next row, if it only closes the block that ends here.
  Suggestion? _pastNextRow(List<String> scopes) {
    if (after.isNotEmpty && after != '\r' ||
        line + 1 >= lines.length ||
        !_closingRow.hasMatch(lines[line + 1])) {
      return null;
    }
    final row = lines[line + 1].trimRight();
    final start = row.length - row.trimLeft().length;
    final next = _scopesAt(tokens[line + 1], start);
    if (_hasScope(next, 'punctuation.definition.tag.begin')) {
      final endsCode = _closesCode.hasMatch(row) &&
          (before.endsWith(';') || _endsValue(scopes));
      // Not from an element that was only opened.
      if (!endsCode && !_hasScope(scopes, 'punctuation.definition.tag.end') ||
          _tagsUntil(line, column).last != null) {
        return null;
      }
    } else if (!_isCode(next) ||
        _header.hasMatch(before) ||
        !_endsBlock(row.substring(start)) &&
            (!_endsValue(scopes) ||
                // A word or number may still go on, but not the last value.
                row[start] == '}' &&
                    _word.hasMatch(before) &&
                    !_isLastValue(next))) {
      return null;
    }
    return Suggestion.past('$after\n$row');
  }

  /// Whether a `}` with [scopes] ends a list of values, and not statements.
  bool _isLastValue(List<String> scopes) =>
      _languageOf(scopes) == _Language.python ||
      _hasScope(scopes, 'meta.objectliteral') && before.contains(':');

  bool _endsValue(List<String> scopes) =>
      _hasScope(scopes, 'punctuation.definition.tag.end') ||
      _endOfValue.hasMatch(before) &&
          !_goesOn.hasMatch(before) &&
          // A `/` or `%` that calculates.
          !(_hasScope(scopes, 'keyword.operator') &&
              (before.endsWith('/') || before.endsWith('%')));

  /// Whether brackets at [scopes] are code, and not text.
  bool _isCode(List<String> scopes) {
    if (_hasScope(scopes, 'punctuation.section.embedded.end')) return true;
    // The `}}` in an f-string is text.
    if (_hasScope(scopes, 'constant.character.escape')) return false;
    final language = _languageOf(scopes);
    return language != null && language != _Language.html;
  }
}

final _closesCode = RegExp(r'^\s*</(?:script|style)>');
final _word = RegExp(r'[\p{L}\p{N}_$%]$', unicode: true);

/// Whether [scopes] are those of the quotes at the `.begin` or `.end` of a
/// string.
bool _isQuote(List<String> scopes, String side) => scopes.any((scope) =>
    scope.startsWith('punctuation.definition.string') && scope.contains(side));
