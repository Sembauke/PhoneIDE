part of 'editor.dart';

class _EditorIndentFormatter extends TextInputFormatter {
  const _EditorIndentFormatter(
      {required this.controller,
      required this.indentSize,
      required this.closesBrackets});

  final TextEditingControllerIDE controller;
  final int indentSize;

  /// Whether there can be a closing bracket that was not typed.
  final bool closesBrackets;
  static final _leadingWhitespace = RegExp(r'^[ \t]*');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final selection = oldValue.selection;
    if (!selection.isValid ||
        selection.end > oldValue.text.length ||
        !newValue.selection.isValid ||
        !newValue.selection.isCollapsed ||
        (newValue.composing.isValid && !newValue.composing.isCollapsed)) {
      return newValue;
    }
    if (closesBrackets) {
      final next = _overClosingQuote(oldValue, newValue) ??
          _overClosingBracket(oldValue, newValue);
      if (next != null) return next;
    }
    final dedented = _backspaceIndentation(oldValue, newValue);
    if (dedented != null) return dedented;
    final start = selection.start;
    final end = selection.end;
    final insertedLength =
        newValue.text.length - (oldValue.text.length - (end - start));
    if ((insertedLength != 1 && insertedLength != 2) ||
        newValue.selection.extentOffset != start + insertedLength ||
        start + insertedLength > newValue.text.length) {
      return newValue;
    }
    final inserted = newValue.text.substring(start, start + insertedLength);
    if ((inserted != '\n' && inserted != '\r\n') ||
        newValue.text.substring(0, start) !=
            oldValue.text.substring(0, start) ||
        newValue.text.substring(start + insertedLength) !=
            oldValue.text.substring(end)) {
      return newValue;
    }

    final beforeCaret = oldValue.text.substring(0, start);
    final line = beforeCaret.substring(beforeCaret.lastIndexOf('\n') + 1);
    var indentation = _leadingWhitespace.firstMatch(line)!.group(0)!;
    final openings = _blockOpeningLines(beforeCaret, controller.language);
    if (openings.contains('\n'.allMatches(beforeCaret).length)) {
      indentation += indentation.contains('\t') ? '\t' : ' ' * indentSize;
    }
    if (indentation.isEmpty) return newValue;
    final caret = newValue.selection.extentOffset;
    return newValue.copyWith(
      text: newValue.text.replaceRange(caret, caret, indentation),
      selection: TextSelection.collapsed(
          offset: caret + indentation.length,
          affinity: newValue.selection.affinity),
      composing: TextRange.empty,
    );
  }

  /// Typing the `)` that is there already goes past it, and removing the `(` of
  /// an empty pair removes both.
  TextEditingValue? _overClosingBracket(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = oldValue.text;
    final caret = oldValue.selection.extentOffset;
    if (!oldValue.selection.isCollapsed || !text.startsWith(')', caret)) {
      return null;
    }
    final code = _bracketCode(text);
    if (code == null || code[caret] != ')') return null;
    if (newValue.selection.extentOffset == caret + 1 &&
        newValue.text == text.replaceRange(caret, caret, ')')) {
      return _missesClosingBracket(code, caret)
          ? null
          : oldValue.copyWith(
              selection: TextSelection.collapsed(offset: caret + 1),
              composing: TextRange.empty);
    }
    if (caret > 0 &&
        code[caret - 1] == '(' &&
        newValue.selection.extentOffset == caret - 1 &&
        newValue.text == text.replaceRange(caret - 1, caret, '')) {
      return newValue.copyWith(
          text: text.replaceRange(caret - 1, caret + 1, ''));
    }
    return null;
  }

  /// The same for the quotes around the value of an attribute.
  TextEditingValue? _overClosingQuote(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = oldValue.text;
    final caret = oldValue.selection.extentOffset;
    if (!oldValue.selection.isCollapsed ||
        !text.startsWith('"', caret) ||
        !_isAttributeQuote(text, caret, '.end')) {
      return null;
    }
    if (newValue.text == text.replaceRange(caret, caret, '"')) {
      return oldValue.copyWith(
          selection: TextSelection.collapsed(offset: caret + 1),
          composing: TextRange.empty);
    }
    return caret > 0 &&
            newValue.text == text.replaceRange(caret - 1, caret, '') &&
            _isAttributeQuote(text, caret - 1, '.begin')
        ? newValue.copyWith(text: text.replaceRange(caret - 1, caret + 1, ''))
        : null;
  }

  bool _isAttributeQuote(String text, int offset, String side) {
    final code = controller.text == text ? controller.tokenize() : null;
    if (code == null) return false;
    final before = text.substring(0, offset);
    final row = code.firstLine + '\n'.allMatches(before).length;
    final column = offset - (before.lastIndexOf('\n') + 1);
    final scopes = code.tokens[row]
        .where((token) => token.start <= column && column < token.end)
        .expand((token) => token.scopes);
    return scopes.any((scope) =>
            scope.startsWith('meta.attribute.') ||
            scope.startsWith('meta.tag.attributes')) &&
        scopes.any(
            (scope) => scope.startsWith('punctuation.definition.string$side'));
  }

  /// [text] with spaces for everything that isn't code.
  String? _bracketCode(String text) {
    if (controller.text != text) return null;
    final code = controller.tokenize();
    if (code == null) return null;
    final masked = text.codeUnits.toList();
    var offset = 0;
    for (var row = code.firstLine;
        row < code.lines.length && offset < text.length;
        row++) {
      for (final token in code.tokens[row]) {
        if (_isBracketCode(token.scopes)) continue;
        for (var i = token.start;
            i < token.end && offset + i < text.length;
            i++) {
          masked[offset + i] = 32;
        }
      }
      offset += code.lines[row].length + 1;
    }
    return String.fromCharCodes(masked);
  }

  bool _isBracketCode(List<String> scopes) {
    for (final scope in scopes.reversed) {
      if (scope.startsWith('source.') ||
          scope.startsWith('meta.template.expression') ||
          scope.startsWith('meta.embedded.expression')) {
        return true;
      }
      if (scope.startsWith('string') ||
          scope.startsWith('comment') ||
          scope.startsWith('meta.jsx.children')) {
        return false;
      }
    }
    return LanguageRegistry.canonicalizeLanguage(controller.language) != 'html';
  }

  /// Whether more brackets are open before [caret] than are closed after it.
  /// The ones in strings and comments don't count.
  static bool _missesClosingBracket(String code, int caret) {
    var open = 0;
    // Not before the statement: a bracket that is missing in earlier code
    // doesn't matter here.
    var closed = 0;
    for (var i = caret - 1; i >= 0 && (code[i] != '\n' || closed > 0); i--) {
      if (')]}'.contains(code[i])) closed++;
      if ('([{'.contains(code[i])) {
        if (closed > 0) {
          closed--;
        } else if (code[i] == '(') {
          open++;
        }
      }
    }
    for (var i = caret; i < code.length && open > 0; i++) {
      if (code[i] == '(') open++;
      if (code[i] == ')') open--;
    }
    return open > 0;
  }

  TextEditingValue? _backspaceIndentation(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final caret = oldValue.selection.extentOffset;
    if (!oldValue.selection.isCollapsed ||
        caret == 0 ||
        newValue.text.length != oldValue.text.length - 1 ||
        newValue.selection.extentOffset != caret - 1 ||
        newValue.text != oldValue.text.replaceRange(caret - 1, caret, '')) {
      return null;
    }
    final lineStart = oldValue.text.lastIndexOf('\n', caret - 1) + 1;
    final prefix = oldValue.text.substring(lineStart, caret);
    if (prefix.isEmpty ||
        _leadingWhitespace.firstMatch(prefix)!.end != prefix.length) {
      return null;
    }

    var column = 0;
    for (final character in prefix.codeUnits) {
      column += character == 9 ? indentSize - column % indentSize : 1;
    }
    final targetColumn = ((column - 1) ~/ indentSize) * indentSize;
    var retainedLength = 0;
    column = 0;
    while (retainedLength < prefix.length) {
      column += prefix.codeUnitAt(retainedLength) == 9
          ? indentSize - column % indentSize
          : 1;
      if (column > targetColumn) break;
      retainedLength++;
    }
    final target = lineStart + retainedLength;
    return newValue.copyWith(
      text: oldValue.text.replaceRange(target, caret, ''),
      selection: TextSelection.collapsed(
          offset: target, affinity: newValue.selection.affinity),
      composing: TextRange.empty,
    );
  }
}
