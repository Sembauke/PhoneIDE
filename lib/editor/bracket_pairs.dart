import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:phone_ide/highlighting/engine/language_registry.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';

const _closers = {'(': ')', '[': ']', '{': '}'};
const _openers = {')': '(', ']': '[', '}': '{'};
const _languages = {'html', 'css', 'javascript', 'jsx', 'typescript', 'tsx'};

/// What can follow a bracket or quote that gets its closing one. Before other
/// code it is more likely to go around that code.
final _roomToClose = RegExp(r'^(?:$|[\s)\]};,:>]|</)');
final _nameBefore = RegExp(r'[\p{L}\p{N}_$]$', unicode: true);
final _openedTag = RegExp(r'^<([\w.:-]*)');
final _closingTag = RegExp(r'^</([\w.:-]*)');

/// A `/` that can't divide starts a regular expression.
final _inRegex =
    RegExp(r'((?:^|[=(,:\[!&|?;{]|=>|\b(?:return|throw|case|typeof)'
        r'|\b(?:if|while)\s*\((?:[^()]|\([^()]*\))*\))\s*)'
        r'/(?![/*>])(?:[^/\\\[]|\\.|\[(?:[^\]\\]|\\.)*(?:\]|$))*\\?$');
final _escape = RegExp(r'(?<!\\)(?:\\\\)*\\$');

/// A script that isn't JavaScript.
final _dataType = RegExp(
    r'''\stype\s*=\s*["']?(?!["'\s>]|module|text/babel|[\w/+.-]*script)''',
    caseSensitive: false);

/// The start of an attribute that has code.
final _codeAttribute =
    RegExp(r'''\s(?:on\w+|style)\s*=\s*["']?''', caseSensitive: false);
final _valueOfAttribute = RegExp(r'=\s*$');
final _indentation = RegExp(r'[ \t]*');
final _space = RegExp(r'^\s*');
final _endOfRow = RegExp(r'[ \t]*\n');

/// Where the cursor is, for a bracket or quote that is typed there.
enum _Place {
  code,

  /// Code in an attribute of HTML. The quote around it would end it.
  codeInAttribute,

  /// Between the `<` and `>` of a tag.
  tag,

  /// The text of a page or an element.
  text,
  template,
  stringOrComment,
}

/// Closes brackets and quotes while they are typed, outside Python.
///
/// It keeps no record of what it added. A closing one is treated the same,
/// whoever typed it, which also works after an undo or in code that was there.
class BracketPairs {
  /// [tokens] are what the highlighter found in each of [lines]. [text] starts
  /// at [firstLine] of these, and can be only a part of the document.
  BracketPairs(this.language, this.text, this.lines, this.tokens,
      {this.firstLine = 0, this.indentSize = 2});

  final String language;
  final String text;
  final List<String> lines;
  final List<List<Token>> tokens;
  final int firstLine;
  final int indentSize;

  static bool supports(String language) =>
      _languages.contains(LanguageRegistry.canonicalizeLanguage(language));

  /// The edit from [old] to [next] with what belongs to a pair, or null if it
  /// is an ordinary edit.
  TextEditingValue? format(TextEditingValue old, TextEditingValue next) {
    if (!old.selection.isCollapsed || old.text != text) return null;
    final caret = old.selection.extentOffset;
    if (caret > 0 &&
        next.selection.extentOffset == caret - 1 &&
        next.text == text.replaceRange(caret - 1, caret, '')) {
      return _backspace(caret);
    }
    final length = next.text.length - text.length;
    if (length < 1 ||
        length > 2 ||
        next.selection.extentOffset != caret + length) {
      return null;
    }
    final typed = next.text.substring(caret, caret + length);
    if (next.text != text.replaceRange(caret, caret, typed)) return null;
    return switch (typed) {
      '\n' || '\r\n' => _enter(caret, typed),
      '(' || '[' || '{' => _open(caret, typed),
      ')' || ']' || '}' => _close(caret, typed),
      '"' || "'" || '`' => _quote(caret, typed),
      // Some keyboards type these. They are made straight afterwards.
      '“' || '”' => _quote(caret, '"'),
      '‘' || '’' => _quote(caret, "'"),
      _ => null,
    };
  }

  TextEditingValue _value(String text, int caret) => TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: caret));

  TextEditingValue _addPair(int caret, String open, String close) =>
      _value(text.replaceRange(caret, caret, '$open$close'), caret + 1);

  TextEditingValue? _open(int caret, String open) {
    if (_isEscaped(caret)) return null;
    final after = _restOfLine(caret);
    final place = _placeAt(caret);
    if (place == _Place.template) {
      return open == '{' &&
              text.substring(0, caret).endsWith(r'$') &&
              !_isEscaped(caret - 1) &&
              (after.startsWith('`') || _roomToClose.hasMatch(after)) &&
              !_isExpressionClosed(caret)
          ? _addPair(caret, open, '}')
          : null;
    }
    final isJsx = LanguageRegistry.canonicalizeLanguage(language) != 'html';
    final fits = switch (place) {
      _Place.code || _Place.codeInAttribute => true,
      // An expression in JSX.
      _Place.tag || _Place.text => isJsx && open == '{',
      _ => false,
    };
    return fits && _hasRoom(place, after) && !_isClosed(caret, open)
        ? _addPair(caret, open, _closers[open]!)
        : null;
  }

  /// Whether a `}` for `${` at [caret] is in the rest of the template.
  bool _isExpressionClosed(int caret) {
    final end = text.indexOf('`', caret);
    var opened = 0;
    for (var i = caret; i < end; i++) {
      if (text[i] == '{') opened++;
      if (text[i] == '}' && --opened < 0) return true;
    }
    return false;
  }

  bool _hasRoom(_Place place, String after) =>
      _roomToClose.hasMatch(after) ||
      place == _Place.tag && after.startsWith('/>') ||
      // Or at the end of the attribute.
      place == _Place.codeInAttribute && after.startsWith(RegExp('["\']'));

  /// Whether the character at [offset] comes after a backslash that counts.
  bool _isEscaped(int offset) {
    final start = math.max(0, offset - 20);
    return _escape.hasMatch(text.substring(start, offset));
  }

  TextEditingValue? _close(int caret, String close) {
    if (!text.startsWith(close, caret)) return _closeBelow(caret, close);
    return _code[_start + caret] == close &&
            // A regular expression that isn't finished looks like code.
            _placeAt(caret) != _Place.stringOrComment &&
            !_misses(caret, _openers[close]!)
        ? _value(text, caret + 1)
        : null;
  }

  /// Goes to the [close] of a block from an empty row right above it, instead
  /// of adding another one there. The empty row goes.
  TextEditingValue? _closeBelow(int caret, String close) {
    final start = caret == 0 ? -1 : text.lastIndexOf('\n', caret - 1);
    if (start < 0 || text.substring(start, caret).trim().isNotEmpty) {
      return null;
    }
    final space = _space.stringMatch(text.substring(caret))!;
    final at = caret + space.length;
    final newline = text.lastIndexOf('\n', at);
    if (newline < caret ||
        !text.startsWith(close, at) ||
        _code[_start + at] != close) {
      return null;
    }
    // All of them have to be there, also those of the blocks around this one.
    final opened = [for (final i in _openedBefore(caret)) _code[i]];
    return _matchAfter(at, opened) && opened.isEmpty
        ? _value(
            text.replaceRange(start, newline, ''), at + 1 - (newline - start))
        : null;
  }

  TextEditingValue? _quote(int caret, String quote) {
    if (text.startsWith(quote, caret) &&
        (_isQuoteAt(caret, '.end') ||
            _isEmptyString(caret) ||
            _styleTextAt(caret) == quote)) {
      return _value(text, caret + 1);
    }
    if (_isEscaped(caret)) return null;
    final before = text.substring(0, caret);
    // Not for an apostrophe. A name before a template is a function.
    bool fitsCode() =>
        !before.endsWith(quote) &&
        (quote == '`' ? _isScript(caret) : !_nameBefore.hasMatch(before));
    final place = _placeAt(caret);
    final fits = switch (place) {
      _Place.code => fitsCode(),
      _Place.codeInAttribute => _canBeInAttribute(caret, quote) && fitsCode(),
      _Place.tag => quote != '`' && _valueOfAttribute.hasMatch(before),
      _ => false,
    };
    return fits && _hasRoom(place, _restOfLine(caret))
        ? _addPair(caret, quote, quote)
        : null;
  }

  /// Whether the attribute at [caret] is in quotes, but not in this [quote].
  bool _canBeInAttribute(int caret, String quote) {
    final (:row, :column, isSameLine: _) = _codeBefore(caret);
    final scopes = _scopesIn(row, column - 1);
    return _hasScope(scopes, 'string.quoted.double.html') && quote != '"' ||
        _hasScope(scopes, 'string.quoted.single.html') && quote != "'";
  }

  /// Removes both of an empty pair.
  TextEditingValue? _backspace(int caret) {
    if (caret == text.length) return null;
    final open = text[caret - 1];
    final close = text[caret];
    final isPair = _closers[open] == close
        ? _code[_start + caret - 1] == open && _code[_start + caret] == close
        : _isEmptyString(caret);
    return isPair
        ? _value(text.replaceRange(caret - 1, caret + 1, ''), caret - 1)
        : null;
  }

  /// Whether [caret] is between two quotes, also where a string can't be.
  bool _isEmptyString(int caret) =>
      caret > 0 &&
      caret < text.length &&
      text[caret - 1] == text[caret] &&
      '"\'`'.contains(text[caret]) &&
      const {_Place.code, _Place.codeInAttribute, _Place.tag}
          .contains(_placeAt(caret - 1));

  /// Gives the cursor a row of its own between a pair.
  TextEditingValue? _enter(int caret, String newline) {
    if (caret == 0 || caret == text.length) return null;
    final open = text[caret - 1];
    final int? row;
    if (open == '>') {
      row = _openedTagRow(caret);
    } else {
      final at = _start + caret;
      final isPair = _closers[open] == text[caret] &&
          _code[at - 1] == open &&
          _code[at] == text[caret];
      row = isPair ? _positionOf(caret).$1 : null;
    }
    if (row == null) return null;
    final indentation = _indentation.matchAsPrefix(lines[row])![0]!;
    final unit = indentation.contains('\t') ? '\t' : ' ' * indentSize;
    final middle = '$newline$indentation$unit';
    return _value(
        text.replaceRange(caret, caret, '$middle$newline$indentation'),
        caret + middle.length);
  }

  /// The row of the tag that opens the element, if [caret] is between that one
  /// and the tag that closes it.
  int? _openedTagRow(int caret) {
    final closing = _closingTag.firstMatch(_restOfLine(caret))?[1];
    if (closing == null ||
        text.substring(0, caret).endsWith('/>') ||
        !_hasScope(_scopesAt(caret - 1), 'punctuation.definition.tag.end') ||
        !_hasScope(_scopesAt(caret), 'punctuation.definition.tag.begin')) {
      return null;
    }
    final (row, column) = _positionOf(caret);
    final tag = _tagBefore(row, column);
    if (tag == null) return null;
    final name = _openedTag.firstMatch(tag.text)?[1];
    return name?.toLowerCase() == closing.toLowerCase() ? tag.row : null;
  }

  /// The tag that ends at [column] of [row], and the row it starts at.
  ({int row, String text})? _tagBefore(int row, int column) {
    var text = '';
    for (var at = row; at >= 0; at--) {
      final line = at == row ? lines[at].substring(0, column) : lines[at];
      for (final token in tokens[at].reversed) {
        if (token.start < line.length &&
            token.scopes.isNotEmpty &&
            _hasScope(
                [token.scopes.last], 'punctuation.definition.tag.begin')) {
          return (row: at, text: line.substring(token.start) + text);
        }
      }
      text = '\n$line$text';
    }
    return null;
  }

  String _restOfLine(int caret) {
    final end = text.indexOf('\n', caret);
    return text.substring(caret, end < 0 ? text.length : end);
  }

  /// Whether there is a closing bracket already for an [open] at [caret].
  bool _isClosed(int caret, String open) {
    final close = _closers[open]!;
    final start = _start + caret;
    if (!_code.contains(close, start)) return false;
    final opened = [for (final i in _openedBefore(caret)) _code[i]];
    var around = opened.length;
    for (var i = start; i < _code.length; i++) {
      final character = _code[i];
      // What comes after the statement can't close it.
      if (character == ';' &&
          open != '{' &&
          opened.length <= around &&
          (i + 1 == _code.length || _code[i + 1] == '\n')) {
        return false;
      }
      if (_closers.containsKey(character)) opened.add(character);
      final opener = _openers[character];
      if (opener == null) continue;
      if (opened.isEmpty || opened.last != opener) return character == close;
      opened.removeLast();
      around = math.min(around, opened.length);
    }
    return false;
  }

  /// Whether an [open] before [caret] has no closing bracket after it.
  bool _misses(int caret, String open) {
    final all = _openedBefore(caret);
    var first = all.length;
    // The brackets that are opened in the statement.
    var closed = 0;
    var i = _start + caret - 1;
    for (; i >= 0 && (_code[i] != '\n' || closed > 0); i--) {
      if (_openers.containsKey(_code[i])) closed++;
      if (_closers.containsKey(_code[i]) && --closed < 0) {
        closed = 0;
        if (first > 0) first--;
      }
    }
    // A bracket that is missing in earlier code doesn't matter if it has one,
    // unless this row is clearly a part of that code.
    if (all.skip(first).any((i) => _code[i] == open)) {
      var indentation = _indentationAt(i + 1);
      while (first > 0 &&
          _code[all[first - 1]] != '{' &&
          _code.startsWith(_endOfRow, all[first - 1] + 1) &&
          _indentationAt(all[first - 1]) < indentation) {
        indentation = _indentationAt(all[--first]);
      }
    } else {
      first = 0;
    }
    final opened = [for (final i in all.skip(first)) _code[i]];
    _matchAfter(caret, opened);
    return opened.contains(open);
  }

  /// How far the row at [offset] in the document is indented.
  int _indentationAt(int offset) {
    final start = offset == 0 ? 0 : _document.lastIndexOf('\n', offset - 1) + 1;
    return _indentation.matchAsPrefix(_document, start)!.end - start;
  }

  /// Where the brackets before [caret] are that aren't closed there.
  List<int> _openedBefore(int caret) {
    final opened = <int>[];
    for (var i = 0; i < _start + caret; i++) {
      final character = _code[i];
      if (_closers.containsKey(character)) opened.add(i);
      final opener = _openers[character];
      if (opener == null) continue;
      final at = opened.lastIndexWhere((i) => _code[i] == opener);
      if (at >= 0) opened.length = at;
    }
    return opened;
  }

  /// Leaves the ones in [opened] that the code from [start] doesn't close.
  /// Returns whether all it closes fits.
  bool _matchAfter(int start, List<String> opened) {
    for (var i = _start + start; i < _code.length && opened.isNotEmpty; i++) {
      if (_closers.containsKey(_code[i])) opened.add(_code[i]);
      final opener = _openers[_code[i]];
      if (opener == null) continue;
      if (opened.last != opener) return false;
      opened.removeLast();
    }
    return true;
  }

  /// Where [text] starts in the document.
  late final int _start = [
    for (final line in lines.take(firstLine)) line.length + 1
  ].fold(0, (sum, length) => sum + length);

  late final String _document = lines.join('\n');

  /// The document with spaces for everything that isn't code. Brackets can
  /// also be closed outside of [text].
  late final String _code = () {
    final masked = _document.codeUnits.toList();
    final isCode = Map<List<String>, bool>.identity();
    var offset = 0;
    for (var row = 0; row < lines.length; row++) {
      for (final token in tokens[row]) {
        if (isCode.putIfAbsent(token.scopes, () => _isCode(token.scopes))) {
          continue;
        }
        masked.fillRange(offset + token.start, offset + token.end, 32);
      }
      offset += lines[row].length + 1;
    }
    // An escaped one in a selector is a part of the name.
    for (var i = 0; i < masked.length - 1; i++) {
      if (masked[i] == 92) masked[++i] = 32;
    }
    return String.fromCharCodes(masked);
  }();

  bool _isCode(List<String> scopes) {
    if (_hasScope(scopes, 'comment')) return false;
    for (final scope in scopes.reversed) {
      if (_startsCode(scope) ||
          _isAroundCode(scope, scopes) ||
          scope.startsWith('punctuation.section.embedded')) {
        return true;
      }
      if (scope.startsWith('string') || scope.startsWith('meta.jsx.children')) {
        return false;
      }
    }
    return LanguageRegistry.canonicalizeLanguage(language) != 'html';
  }

  static bool _startsCode(String scope) =>
      scope.startsWith('source.') &&
          scope != 'source.unknown' &&
          !scope.endsWith('-ignored-vscode') ||
      scope.startsWith('meta.template.expression') ||
      scope.startsWith('meta.embedded.expression');

  /// Whether [scope] is the value of an attribute that has code.
  static bool _isAroundCode(String scope, List<String> scopes) =>
      scope.startsWith('string') &&
      scope.endsWith('.html') &&
      _hasScope(scopes, 'meta.embedded.line');

  /// What [caret] is in, by the code before it.
  _Place _placeAt(int caret) {
    final isHtml = LanguageRegistry.canonicalizeLanguage(language) == 'html';
    final (:row, :column, :isSameLine) = _codeBefore(caret);
    if (column == 0) return isHtml ? _Place.text : _Place.code;
    final before = lines[row].substring(0, column);
    final place = _placeAfter(row, column, isSameLine, isHtml);
    if (place == _Place.codeInAttribute && _styleTextAt(caret) != null) {
      return _Place.stringOrComment;
    }
    return isSameLine &&
            const {_Place.code, _Place.codeInAttribute}.contains(place) &&
            _isScript(caret) &&
            _isInRegex(row, before, place == _Place.codeInAttribute)
        ? _Place.stringOrComment
        : place;
  }

  /// Whether [before] on [row] ends in a regular expression. The highlighter
  /// only knows one that is complete.
  bool _isInRegex(int row, String before, bool inAttribute) {
    final start = math.max(
        inAttribute ? _startOfAttribute(before) : 0, before.length - 500);
    final match = _inRegex.firstMatch(before.substring(start));
    if (match == null) return false;
    final scopes = _scopesIn(row, start + match.start + match[1]!.length);
    return _isCode(scopes) || _hasScope(scopes, 'string.regexp');
  }

  int _startOfAttribute(String before) {
    var start = 0;
    for (final match in _codeAttribute.allMatches(before)) {
      start = match.end;
    }
    return start;
  }

  /// The quote of the string that [caret] is in, or `*` for a comment, in the
  /// style of an element. The highlighter doesn't know these there.
  String? _styleTextAt(int caret) {
    final (row, column) = _positionOf(caret);
    if (column == 0) return null;
    final scopes = _scopesIn(row, column - 1);
    if (!_hasScope(scopes, 'meta.attribute.style')) return null;
    final before = lines[row].substring(0, column);
    String? inside;
    for (var i = _startOfAttribute(before); i < column; i++) {
      final character = before[i];
      if (inside == '*') {
        if (before.startsWith('*/', i)) {
          inside = null;
          i++;
        }
      } else if (character == r'\') {
        i++;
      } else if (inside != null) {
        if (character == inside) inside = null;
      } else if (before.startsWith('/*', i)) {
        inside = '*';
        i++;
      } else if (character == '"' || character == "'") {
        inside = character;
      }
    }
    return inside;
  }

  /// The end of the last row with code before [caret]. Before the first row of
  /// a region is the code above it.
  ({int row, int column, bool isSameLine}) _codeBefore(int caret) {
    var (row, column) = _positionOf(caret);
    final isSameLine = column > 0;
    while (column == 0 && row > 0) {
      row--;
      column = lines[row].length;
    }
    return (row: row, column: column, isSameLine: isSameLine);
  }

  /// Whether code at [caret] is JavaScript, and not CSS.
  bool _isScript(int caret) {
    if (LanguageRegistry.canonicalizeLanguage(language) == 'css') return false;
    final (:row, :column, isSameLine: _) = _codeBefore(caret);
    return column == 0 ||
        !_scopesIn(row, column - 1).any((scope) =>
            scope.startsWith('source.css') ||
            scope.startsWith('meta.tag.metadata.style'));
  }

  _Place _placeAfter(int row, int column, bool isSameLine, bool isHtml) {
    final scopes = _scopesIn(row, column - 1);
    final before = lines[row].substring(0, column);
    final inTag = _hasScope(scopes, 'meta.tag');
    if (_hasScope(scopes, 'punctuation.definition.tag.end')) {
      // In a script or style, code follows.
      return _hasScope(scopes, 'meta.tag.metadata.style.start') ||
              _hasScope(scopes, 'meta.tag.metadata.script.start') &&
                  !_dataType.hasMatch(_tagBefore(row, column)?.text ?? '')
          ? _Place.code
          : _Place.text;
    }
    // Also when it has code as an example.
    if (_isInComment(scopes, before, isSameLine)) return _Place.stringOrComment;
    final isEndOfString = scopes.any(_isEndOfString);
    if (isEndOfString && scopes.any((scope) => scope.endsWith('.end.html'))) {
      return _Place.tag;
    }
    var inString = false;
    for (final scope in scopes.reversed) {
      if (scope.startsWith('punctuation.definition.template-expression.end')) {
        return _Place.template;
      }
      if (scope.startsWith('punctuation.section.embedded.end')) {
        return scopes.any((scope) => scope.startsWith('meta.jsx.children'))
            ? _Place.text
            : _Place.tag;
      }
      if (_startsCode(scope) ||
          _isAroundCode(scope, scopes) ||
          scope.startsWith('punctuation.section.embedded.begin')) {
        return _hasScope(scopes, 'meta.attribute.')
            ? _Place.codeInAttribute
            : _Place.code;
      }
      if (scope.startsWith('string') && !inString) {
        inString = true;
        if (isEndOfString) continue;
        if (scope.startsWith('string.template')) return _Place.template;
        // A string that isn't closed ends with the line, without a backslash.
        if (isSameLine || isHtml || _escape.hasMatch(before)) {
          return _Place.stringOrComment;
        }
      }
      if (scope.startsWith('meta.jsx.children')) return _Place.text;
    }
    if (inTag) return _Place.tag;
    return isHtml ? _Place.text : _Place.code;
  }

  bool _isInComment(List<String> scopes, String before, bool isSameLine) {
    if (_hasScope(scopes, 'comment.line')) return isSameLine;
    return _hasScope(scopes, 'comment') &&
        !before.endsWith('*/') &&
        !before.endsWith('-->');
  }

  bool _isEndOfString(String scope) =>
      scope.startsWith('punctuation.definition.string') &&
      scope.contains('.end');

  bool _isQuoteAt(int offset, String side) => _scopesAt(offset).any((scope) =>
      scope.startsWith('punctuation.definition.string') &&
      scope.contains(side) &&
      !_hasScope(_scopesAt(offset), 'string.regexp'));

  (int, int) _positionOf(int offset) {
    final before = text.substring(0, offset);
    return (
      firstLine + '\n'.allMatches(before).length,
      offset - (before.lastIndexOf('\n') + 1)
    );
  }

  List<String> _scopesAt(int offset) {
    final (row, column) = _positionOf(offset);
    return _scopesIn(row, column);
  }

  List<String> _scopesIn(int row, int column) {
    for (final token in tokens[row]) {
      if (token.start <= column && column < token.end) return token.scopes;
    }
    return const [];
  }
}

bool _hasScope(List<String> scopes, String name) =>
    scopes.any((scope) => scope.startsWith(name));
