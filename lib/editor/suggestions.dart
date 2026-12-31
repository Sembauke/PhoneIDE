/// Guesses the rest of the word that is being typed, from the names that are
/// already in the document and the words of its language.
library;

import 'dart:math' as math;

import '../highlighting/engine/language_registry.dart';
import '../highlighting/engine/tokenizer.dart';
import 'suggestion_words.dart';

part 'suggestion_punctuation.dart';
part 'suggestion_steps.dart';

class Suggestion {
  const Suggestion(this.text, {int? caret, String? word})
      : caret = caret ?? text.length,
        word = word ?? text,
        past = 0,
        endsTag = false,
        endsValue = false;

  /// Ends a tag that opens an element. [text] starts with the rest of its name.
  const Suggestion.endTag(this.text, {required this.caret, required this.word})
      : past = 0,
        endsTag = true,
        endsValue = false;

  /// Ends a value in CSS.
  const Suggestion.endValue()
      : text = ';',
        caret = 1,
        word = ';',
        past = 0,
        endsTag = false,
        endsValue = true;

  /// Adds nothing, but takes the cursor past [code].
  Suggestion.past(String code)
      : text = '',
        caret = 0,
        word = code.trim(),
        past = code.length,
        endsTag = false,
        endsValue = false;

  /// What to add at the cursor.
  final String text;

  /// Where in [text] the cursor goes: before a closing tag, for example.
  final int caret;

  /// The whole word, with what was typed of it already, or the code that the
  /// cursor goes past.
  final String word;

  /// How much of the code after the cursor it goes past.
  final int past;

  /// Whether it only ends the tag at the cursor.
  final bool endsTag;

  /// Whether it is the `;` after a value.
  final bool endsValue;
}

enum _Language { html, css, javascript, python }

final _name = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*', unicode: true);
final _cssName = RegExp(r'-{0,2}[a-zA-Z_][\w-]*');
final _nameBefore = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*$', unicode: true);

/// Not the unit of a number or a part of a color.
final _cssNameBefore = RegExp(r'(?<![\w#.-])-{0,2}[a-zA-Z_][\w-]*$');

/// What may come after the cursor: only what closes something.
final _closers = RegExp(r'''^(?:[\s)\]}>"'`;,:]*(?:$|/>|</)|\s*/?>)''');

/// A name after one of these is a new one, which can't be guessed.
final _declares = RegExp(
    r'(?:^|[^\w$.])(?:const|let|var|function\*?|class|def|as|interface|type|enum)\s+$');
final _newParameter = RegExp(
    r'(?:^|[^\w$.])(?:def\s+\w+|function\*?\s*[\w$]*)\s*\((?:(?:[^()]|\([^()]*\))*,)?\s*(?:\*{1,2}|\.{3})?$');
final _memberOf = RegExp(
    r'(?:([\p{L}_$][\p{L}\p{N}_$]*)|[)\]}"' "'" r'`]|^)\s*\??\.$',
    unicode: true);

/// A `/` that can't divide starts a regular expression.
final _inRegex = RegExp(r'(?:^|[=(,:\[!&|?;{]|\breturn)\s*/(?:[^/\\{]|\\.)*$');

/// A statement can't start here, only a value.
final _inExpression = RegExp(r'(?:[=(,\[?&|!+*/<%-]|\breturn)\s*$');
final _loopVariable = RegExp(
    r'(?:^|\W)for\s*\(?\s*(?:(?:const|let|var)\s+)?([\w$]+)\s+(?:in|of)\s+$');
final _typeArguments = RegExp(r'[\w$]<(?:[\w$\s,|<>\[\]]*[\s,|<\[])?$');
final _pythonModule =
    RegExp(r'^\s*(?:import|from)\s+(?:[\w.]+(?:\s+as\s+\w+)?\s*,\s*)*$');
final _pythonImport = RegExp(r'^\s*from\s+([\w.]+)\s+import\s');
final _pythonPackage = RegExp(r'^\s*(?:import|from)\s+[\w.,\s]*\.$');
final _method = RegExp(r'^\s+(?:async\s+)?def\s+$');
final _pythonLoop = RegExp(r'(?:^|\W)for\s+(?:\w+\s*,\s*)*$');

final _openingTag = RegExp(r'<([a-zA-Z][\w.-]*)$');
final _insideTag = RegExp(r'<([a-zA-Z][\w.-]*)\s[^<]*$');
final _closingTag = RegExp(r'</([\w.-]*)$');

/// What can follow a tag without an end: a closing tag, or the end of an
/// expression in JSX.
final _tagCanEnd = RegExp(r'^\s*(?:$|</|[)\]};,:])');

/// A row that can only be a part of the tag above it.
final _restOfTag =
    RegExp(r'^\s*(?:/?>|\{\s*\.{3}|[\w:-]+\s*=|[\w:-]+(?:\s+[\w:-]+)*\s*/?>)');
final _firstWord = RegExp(r'^\s*([\w-]+)');

/// Before the `<` of a comparison, and not of a tag.
final _compared = RegExp(r'''[\w$)\]"'`](?<!\b(?:return|default))\s*$''');
final _tagOrComment = RegExp(r'<!--|/\*|<(/?)([a-zA-Z][\w.:-]*)');
final _attribute = RegExp(r'\s([a-zA-Z-]+)$');
final _cssProperty = RegExp(r'(?:^|[{;])\s*([\w-]+)$');
final _cssSeparator = RegExp('[;{}]');
final _cssValue = RegExp(r'^\s*([\w-]+)\s*:', multiLine: true);
final _cssFunction = RegExp(r'([\w-]*)\((?:[^()]|\([^()]*\))*$');

/// The fewest characters worth a tap.
const _least = 2;

/// Suggests how to go on at [column] of [line], or null if there is no good
/// guess. [tokens] are what the highlighter found in each of [lines], for a
/// document in [language].
Suggestion? suggestAt(String language, List<String> lines,
        List<List<Token>> tokens, int line, int column) =>
    _suggesterFor(language, lines, tokens, line, column)?.suggest();

/// Suggests to go past the code that closes something at [column] of [line],
/// or null if there is none. See [suggestAt].
Suggestion? stepAt(String language, List<String> lines,
        List<List<Token>> tokens, int line, int column) =>
    _suggesterFor(language, lines, tokens, line, column)?.step();

_Suggester? _suggesterFor(String language, List<String> lines,
    List<List<Token>> tokens, int line, int column) {
  final name = LanguageRegistry.canonicalizeLanguage(language);
  final main = _languages[name];
  if (main == null) return null;
  final isTypeScript = name == 'typescript' || name == 'tsx';
  return _Suggester(main, isTypeScript, lines, tokens, line, column);
}

const _languages = {
  'html': _Language.html,
  'css': _Language.css,
  'javascript': _Language.javascript,
  'jsx': _Language.javascript,
  'typescript': _Language.javascript,
  'tsx': _Language.javascript,
  'python': _Language.python,
};

class _Suggester {
  _Suggester(this.main, this.isTypeScript, this.lines, this.tokens, this.line,
      this.column);

  final _Language main;
  final bool isTypeScript;
  final List<String> lines;
  final List<List<Token>> tokens;
  final int line;
  final int column;

  /// The end of it is enough. Patterns are slow on thousands of characters.
  late final String before =
      lines[line].substring(math.max(0, column - 500), column);
  late final String after = lines[line].substring(column);

  Suggestion? suggest() {
    if (column == 0 || !_closers.hasMatch(after)) return null;
    final scopes = _scopesAt(tokens[line], column - 1);
    final language = _languageOf(scopes);
    if (_hasScope(scopes, 'comment')) return null;

    final hasTags = main == _Language.html ||
        _hasScope(scopes, 'meta.tag') ||
        _hasScope(scopes, 'meta.jsx');
    if (hasTags && !(language != main && _hasScope(scopes, 'string'))) {
      final closing = _closingTag.firstMatch(before);
      if (closing != null) return _closeTag(closing[1]!);
      if (_hasScope(scopes, 'punctuation.definition.tag.end')) {
        return _closeOpenedTag();
      }
    }
    if (language == null) return null;
    final isTag = _hasScope(scopes, 'meta.tag');
    if (isTag && _hasScope(scopes, 'entity.other.attribute-name')) {
      return _suggestAttribute();
    }

    switch (language) {
      case _Language.html:
        return _suggestTag(_openingTag.firstMatch(before)?[1]);
      case _Language.css:
        return _suggestCss(scopes);
      case _Language.javascript:
        final tag = _openingTag.firstMatch(before)?[1];
        if (isTag && tag != null && !_isComparison(tag)) {
          return _suggestTag(tag, names: _typeNames());
        }
        if (_inRegex.hasMatch(before)) return null;
        return _suggestName(language, scopes);
      case _Language.python:
        return _suggestName(language, scopes);
    }
  }

  Suggestion? _suggestName(_Language language, List<String> scopes) {
    final typed = _nameBefore.firstMatch(before)?[0];
    if (typed == null) return null;
    final rest = before.substring(0, before.length - typed.length);
    final isPython = language == _Language.python;
    if (isPython) {
      if (_pythonModule.hasMatch(rest)) {
        return _pick(typed, words: pythonModules);
      }
      if (_pythonPackage.hasMatch(rest)) return null;
      final module = _pythonImport.firstMatch(rest)?[1];
      if (module != null && !_declares.hasMatch(rest)) {
        return _pick(typed, words: pythonMembers[module] ?? const []);
      }
      if (_pythonLoop.hasMatch(rest)) return null;
      if (typed.startsWith('__') && rest.trim() == 'def') {
        return _pick(typed, words: pythonMethods);
      }
    } else if (rest.trim() == 'import') {
      return null;
    }
    if (_declares.hasMatch(rest)) return null;
    if (_newParameter.hasMatch(rest)) {
      return isPython && rest.endsWith('(')
          ? _pick(typed, words: const ['self'])
          : null;
    }
    // The name of a field looks the same as a word that starts a member.
    if (_hasScope(scopes, 'variable.object.property')) {
      return _hasScope(scopes, 'meta.class') && rest.trim().isEmpty
          ? _pickInClass(typed)
          : null;
    }
    if (_hasScope(scopes, 'variable.parameter') ||
        _hasScope(scopes, 'meta.definition')) {
      return null;
    }

    final object = _memberOf.firstMatch(rest);
    if (object != null) {
      return _withPunctuation(
          _suggestMember(typed, object[1], language), rest, language,
          isMember: true);
    }

    if (isTypeScript &&
        (_hasScope(scopes, 'meta.type') || _typeArguments.hasMatch(rest))) {
      final type = _pick(typed, words: typeScriptTypes, names: _typeNames());
      if (type != null || _hasScope(scopes, 'meta.type')) return type;
    }
    final words = [
      if (isTypeScript) ...typeScriptWords,
      ...isPython ? pythonWords : javaScriptWords,
    ];
    final statements = isPython ? pythonStatements : javaScriptStatements;
    final isValue = _inExpression.hasMatch(rest) && !rest.endsWith('=> ');
    bool fits(String word) => !isValue || !statements.contains(word);
    final loopVariable = _loopVariable.firstMatch(rest)?[1];
    final startsClass = isPython &&
        line > 0 &&
        rest.trim().isEmpty &&
        lines[line - 1].contains('def __init__');
    final found = _pick(typed,
        first: startsClass ? const ['super'] : const [],
        names: _namesIn(language)
            .where((name) => name != loopVariable && fits(name)),
        words: words.where(fits).toList(),
        orLess: true);
    return _withPunctuation(found, rest, language, isMember: false);
  }

  Suggestion? _pickInClass(String typed) {
    final found =
        _pick(typed, words: isTypeScript ? typeScriptInClass : inClass);
    return found?.word == 'constructor'
        ? Suggestion('${found!.text}()',
            caret: found.text.length + 1, word: found.word)
        : found;
  }

  Suggestion? _suggestMember(String typed, String? object, _Language language) {
    final members =
        language == _Language.python ? pythonMembers : javaScriptMembers;
    if (object == 'this' || object == 'self') {
      // What is stored in a new field often has the same name.
      final words =
          language == _Language.python ? pythonWords : javaScriptWords;
      return _pick(typed,
          names: _namesIn(language, members: true).followedBy(
              _namesIn(language).where((name) => !words.contains(name))),
          shortest: 1,
          orLess: true);
    }
    // What isn't known of a known object is better left out than guessed.
    final known = members[object];
    return known != null
        ? _pick(typed, words: known, shortest: 1, orLess: true)
        : _pick(typed,
            names: _namesIn(language, members: true),
            words: members['']!,
            shortest: 1,
            orLess: true);
  }

  /// Whether the `<` before [name] is a comparison in the `{}` of an element.
  /// The highlighter can take a tag for one too, before it is finished.
  bool _isComparison(String name) {
    final at = before.length - name.length - '<'.length;
    final scopes = _scopesAt(tokens[line], column - name.length - '<'.length);
    return _partOf(scopes) != _TagPart.begin &&
        _compared.hasMatch(before.substring(0, at));
  }

  /// The rest of the name of a tag or, if that is complete, the end of it.
  Suggestion? _suggestTag(String? typed, {Iterable<String> names = const []}) {
    if (typed == null) return null;
    if (typed == 'p') return _endTag(typed, typed);
    final found = _pick(typed, words: htmlTags, names: names, orLess: true);
    if (found == null || found.text.length >= _least) return found;
    return htmlTags.contains(found.word) ? _endTag(typed, found.word) : null;
  }

  /// The end of a tag that has no attributes, and the closing tag.
  Suggestion? _endTag(String typed, String name) {
    if (htmlTagsWithAttributes.contains(name) ||
        !_tagCanEnd.hasMatch(after) ||
        _goesOnBelow()) {
      return null;
    }
    final (:open, last: _) =
        _tagsUntil(line, column - typed.length - '<'.length);
    final isInHead = open.lastIndexOf('head') > open.lastIndexOf('body');
    if (isInHead && !htmlTagsInHead.contains(name)) return null;
    final rest = name.substring(typed.length);
    if (htmlVoidTags.contains(name)) {
      final end = main == _Language.html ? '>' : ' />';
      return Suggestion.endTag('$rest$end',
          caret: rest.length + end.length, word: '<$name$end');
    }
    final around = open.where((tag) => tag == name).length;
    final closing = _isClosedBelow(name, around) ? '' : '</$name>';
    return Suggestion.endTag('$rest>$closing',
        caret: rest.length + 1, word: '<$name>$closing');
  }

  /// The next row with code, if there is none after the cursor on this one.
  String? get _nextRow => after.trim().isNotEmpty
      ? null
      : lines.skip(line + 1).where((row) => row.trim().isNotEmpty).firstOrNull;

  /// Whether the tag has its attributes or its end on the next row with code.
  bool _goesOnBelow() {
    final next = _nextRow;
    if (next == null) return false;
    if (_restOfTag.hasMatch(next)) return true;
    // An attribute without a value, or one that isn't finished.
    final word = _firstWord.firstMatch(next)?[1];
    final attributes = main == _Language.html ? htmlAttributes : jsxAttributes;
    return word != null &&
        (htmlFlags.contains(word.toLowerCase()) ||
            next.trim() == word && attributes.contains(word));
  }

  /// Whether the code after the cursor closes more elements with this [name]
  /// than it opens and the ones [around] the cursor. The highlighter can't tell,
  /// because the next tag is a part of one that has no end.
  bool _isClosedBelow(String name, int around) {
    final isHtml = main == _Language.html;
    final code = [after, ...lines.skip(line + 1)].join('\n');
    var open = around;
    var at = 0;
    int past(String end) {
      final found = code.indexOf(end, at);
      return found < 0 ? code.length : found + end.length;
    }

    while (true) {
      final found = _tagOrComment.allMatches(code, at).firstOrNull;
      if (found == null) return false;
      at = found.end;
      if (found[2] == null) {
        if (found[0] == '<!--') {
          at = past('-->');
        } else if (!isHtml) {
          at = past('*/');
        }
        continue;
      }
      final tag = isHtml ? found[2]!.toLowerCase() : found[2]!;
      at = _endOfTag(code, at);
      if (tag == name) {
        if (found[1] == '/') {
          if (--open < 0) return true;
        } else if (code[at - 1] != '/') {
          open++;
        }
      }
      if (isHtml && found[1] == '' && (tag == 'script' || tag == 'style')) {
        final end = code.indexOf('</$tag', at);
        at = end < 0 ? code.length : end;
      }
    }
  }

  /// Where the `>` of a tag is, or where the next one starts if it has none.
  /// Not one in the value of an attribute.
  int _endOfTag(String code, int start) {
    var depth = 0;
    for (var i = start; i < code.length; i++) {
      switch (code[i]) {
        case '"' || "'" || '`':
          final end = code.indexOf(code[i], i + 1);
          if (end > 0) i = end;
        case '{' when main != _Language.html:
          depth++;
        case '}' when depth > 0:
          depth--;
        case '>' || '<' when depth == 0:
          return i;
      }
    }
    return code.length;
  }

  Suggestion? _suggestAttribute() {
    final typed = _attribute.firstMatch(' ${before.trimLeft()}')?[1];
    if (typed == null) return null;
    final isHtml = main == _Language.html;
    final tag = _insideTag.firstMatch(before)?[1];
    final found = _pick(typed,
        first: isHtml ? htmlAttributesOf[tag] ?? const [] : const [],
        words: isHtml ? htmlAttributes : jsxAttributes,
        orLess: true);
    // The name has to be complete, or miss more than a letter.
    if (found == null || found.text.length == 1) return null;
    if (!_canHaveValue(found.word)) return found.text.isEmpty ? null : found;
    final isCode = !isHtml && jsxCodeAttribute.hasMatch(found.word);
    return Suggestion('${found.text}${isCode ? '={}' : '=""'}',
        caret: found.text.length + 2, word: found.word);
  }

  bool _canHaveValue(String attribute) =>
      !attribute.endsWith('-') &&
      !htmlFlags.contains(attribute.toLowerCase()) &&
      !(_nextRow ?? after).trimLeft().startsWith('=');

  /// The property and its value until the cursor. It can start rows above it.
  String get _cssDeclaration {
    var code = _cssCode(line).substring(0, column);
    for (var i = line - 1;
        i >= 0 &&
            line - i < 20 &&
            !code.contains(_cssSeparator) &&
            // The one above it can miss its `;`.
            !_cssValue.hasMatch(code);
        i--) {
      code = '${_cssCode(i)}\n$code';
    }
    return code.substring(code.lastIndexOf(_cssSeparator) + 1);
  }

  /// A row with spaces for its comments and quotes for the text in it, so that
  /// only code is left to look for.
  String _cssCode(int row) {
    final text = lines[row];
    final code = StringBuffer();
    var at = 0;
    for (final Token(:start, :end, :scopes) in tokens[row]) {
      final isComment = _hasScope(scopes, 'comment');
      if (!isComment &&
          !_hasScope(scopes, 'string') &&
          !_hasScope(scopes, 'variable.parameter.url')) {
        continue;
      }
      code
        ..write(text.substring(at, start))
        ..write((isComment ? ' ' : '"') * (end - start));
      at = end;
    }
    return (code..write(text.substring(at))).toString();
  }

  Suggestion? _suggestCss(List<String> scopes) {
    final typed = _cssNameBefore.firstMatch(before)?[0];
    if (typed == null || !_hasScope(scopes, 'meta.property-list')) return null;
    if (!_hasScope(scopes, 'meta.property-value')) {
      final property = _cssProperty.firstMatch(before)?[1];
      return _pick(property, words: cssProperties, after: ': ');
    }
    if (typed.startsWith('--')) {
      return _pick(typed, names: _namesIn(_Language.css), shortest: 3);
    }
    final rest = before.substring(0, before.length - typed.length);
    if (rest.endsWith('!')) return _pick(typed, words: const ['important']);

    final declaration = _cssDeclaration;
    final function = _cssFunction.firstMatch(declaration)?[1];
    if (function != null) {
      return _pick(typed, words: cssFunctionValues[function] ?? const []);
    }
    final property = _cssValue.firstMatch(declaration)?[1];
    return _pick(typed, words: [...?cssValues[property], ...cssCommonValues]);
  }

  /// The rest of the tag that closes the open one, of which [typed] is there.
  Suggestion? _closeTag(String typed) {
    final (:open, last: _) =
        _tagsUntil(line, column - typed.length - '</'.length);
    if (open.isEmpty || !open.last.startsWith(typed)) return null;
    final name = open.last;
    final rest =
        name.substring(typed.length) + (after.startsWith('>') ? '' : '>');
    return name.isEmpty || typed.isNotEmpty && rest.length < _least
        ? null
        : Suggestion(rest, word: '</$name>');
  }

  /// The closing tag, right after a tag was opened, unless it is there already.
  Suggestion? _closeOpenedTag() {
    if (after.trim().isNotEmpty && !after.startsWith('</')) return null;
    final (:open, :last) = _tagsUntil(line, column);
    if (open.isEmpty || last != open.last) return null;
    return _isClosed(last!) ? null : Suggestion('</$last>', caret: 0);
  }

  bool _isClosed(String name) {
    var open = 0;
    for (final tag in _tags()) {
      if (tag.name == name) open += tag.isClosing ? -1 : 1;
    }
    return open <= 0;
  }

  /// The elements that are open at [column] of [line], and the last tag if it
  /// opened one.
  ({List<String> open, String? last}) _tagsUntil(int line, int column) {
    final open = <String>[];
    String? last;
    for (final tag in _tags(line, column)) {
      last = null;
      if (tag.isClosing) {
        final at = open.lastIndexOf(tag.name);
        if (at >= 0) open.length = at;
      } else {
        open.add(tag.name);
        if (tag.line == line && tag.end == column) last = tag.name;
      }
    }
    return (open: open, last: last);
  }

  /// The tags that open or close an element, up to [column] of [until]. The
  /// highlighter knows them from what only looks like a tag.
  Iterable<({String name, bool isClosing, int line, int end})> _tags(
      [int? until, int? column]) sync* {
    final isHtml = main == _Language.html;
    final parts = Map<List<String>, _TagPart?>.identity();
    // Tags can be inside of the attributes of another one in JSX.
    final unfinished = <({String name, bool isClosing})>[];
    final end = until ?? lines.length - 1;
    for (var i = 0; i <= end; i++) {
      final text = lines[i];
      for (final token in tokens[i]) {
        if (i == until && token.end > column!) return;
        final part =
            parts.putIfAbsent(token.scopes, () => _partOf(token.scopes));
        if (part == null) continue;
        final found = text.substring(token.start, token.end);
        switch (part) {
          case _TagPart.begin:
            // The `</` of a style or script element is found as two parts.
            if (found == '/' && unfinished.isNotEmpty) {
              unfinished.last = (name: '', isClosing: true);
              continue;
            }
            if (isHtml) unfinished.clear();
            unfinished.add((name: '', isClosing: found.startsWith('</')));
          case _TagPart.name:
            if (unfinished.isEmpty) continue;
            final tag = unfinished.last;
            unfinished.last =
                (name: '${tag.name}$found', isClosing: tag.isClosing);
          case _TagPart.end:
            if (unfinished.isEmpty) continue;
            final tag = unfinished.removeLast();
            final name = isHtml ? tag.name.toLowerCase() : tag.name;
            if (found.startsWith('/') ||
                htmlVoidTags.contains(name) ||
                isHtml && name == 'doctype') {
              continue;
            }
            yield (
              name: isHtml ? name : tag.name,
              isClosing: tag.isClosing,
              line: i,
              end: token.end
            );
        }
      }
    }
  }

  /// Names of components, classes and types start with a capital.
  Iterable<String> _typeNames() => _namesIn(_Language.javascript)
      .where((name) => name[0] != name[0].toLowerCase());

  /// The names in the document that are written in [language], those that were
  /// used last before the cursor first.
  Iterable<String> _namesIn(_Language language, {bool members = false}) {
    final isCss = language == _Language.css;
    final languages = Map<List<String>, bool>.identity();
    final keywords =
        language == _Language.python ? pythonWords : javaScriptWords;
    bool isCode(List<String> scopes) =>
        languages[scopes] ??= _languageOf(scopes) == language;

    Iterable<String> namesOn(int index, {int? before}) {
      final text = lines[index];
      final found = <String>[];
      final onLine = tokens[index];
      var next = 0;
      for (final match in (isCss ? _cssName : _name).allMatches(text)) {
        if (before != null && match.end >= before) break;
        // Both are in order. Looking each one up is slow on a very long line.
        while (next < onLine.length && onLine[next].end <= match.start) {
          next++;
        }
        final isInToken =
            next < onLine.length && onLine[next].start <= match.start;
        if (!isCode(isInToken ? onLine[next].scopes : const [])) continue;
        final scopes = isInToken ? onLine[next].scopes : const <String>[];
        // Not the tags and attributes of JSX, unless it is a component.
        if (!isCss &&
            (_hasScope(scopes, 'entity.other.attribute-name') ||
                _hasScope(scopes, 'entity.name.tag') &&
                    !_hasScope(scopes, 'support.class.component'))) {
          continue;
        }
        final isMethod = _hasScope(scopes, 'meta.definition.method') ||
            language == _Language.python &&
                _method.hasMatch(text.substring(0, match.start));
        final isMember = isMethod ||
            text.startsWith('.', math.max(match.start - 1, 0)) &&
                !text.startsWith('...', math.max(match.start - 3, 0));
        // Not the `else:` or `default:` that starts a block.
        final isKey = members &&
            text.startsWith(':', match.end) &&
            !keywords.contains(match[0]) &&
            (language == _Language.javascript ||
                text.substring(0, match.start).trim().isEmpty);
        if (match[0] == 'constructor') continue;
        if (isCss || (members ? isMember || isKey : !isMember)) {
          found.add(match[0]!);
        }
      }
      return found.reversed;
    }

    return () sync* {
      yield* namesOn(line, before: column);
      for (var i = line - 1; i >= 0; i--) {
        yield* namesOn(i);
      }
      for (var i = line + 1; i < lines.length; i++) {
        yield* namesOn(i);
      }
    }();
  }

  /// Which language is at [scopes], or null where there are only words: in a
  /// string, a comment or the text of an element.
  _Language? _languageOf(List<String> scopes) {
    var isCode = false;
    for (final scope in scopes.reversed) {
      if (scope.startsWith('source.css')) return _Language.css;
      if (scope.startsWith('source.python')) return _Language.python;
      if (scope.startsWith('source.js') || scope.startsWith('source.ts')) {
        return _Language.javascript;
      }
      // The code in the `${}` of a template, the `{}` of an f-string or JSX.
      if (scope.startsWith('meta.template.expression') ||
          scope.startsWith('meta.fstring') ||
          scope.startsWith('meta.embedded.expression')) {
        isCode = true;
      }
      // A tag that is inside of another one.
      if (scope.startsWith('meta.tag')) isCode = true;
      if (!isCode &&
          (scope.startsWith('comment') ||
              scope.startsWith('string') ||
              scope.startsWith('meta.jsx.children'))) {
        return null;
      }
    }
    return main;
  }
}

enum _TagPart { begin, name, end }

_TagPart? _partOf(List<String> scopes) {
  for (final scope in scopes.reversed) {
    if (scope.startsWith('punctuation.definition.tag.begin')) {
      return _TagPart.begin;
    }
    if (scope.startsWith('punctuation.definition.tag.end')) {
      return _TagPart.end;
    }
    if (scope.startsWith('entity.name.tag')) return _TagPart.name;
  }
  return null;
}

/// The first that goes on from [typed]: of the words that are likely here, the
/// [names] in the document and the other words of the language.
///
/// All words are in the order of how much they are used. When the first that
/// fits is complete, or only misses its last letter, then that is probably what
/// is being typed, and not a longer one that starts the same. It is only
/// returned with [orLess], for a caller that has more to add.
Suggestion? _pick(String? typed,
    {List<String> first = const [],
    Iterable<String> names = const [],
    List<String> words = const [],
    int shortest = 2,
    bool orLess = false,
    String after = ''}) {
  if (typed == null || typed.length < shortest) return null;
  if (first.contains(typed) || words.contains(typed)) {
    return orLess ? Suggestion('', word: typed) : null;
  }
  bool fits(String word) => word.startsWith(typed);
  bool isAlmost(String word) => word.length < typed.length + _least;
  Suggestion? found(String word) => isAlmost(word) && !orLess
      ? null
      : Suggestion(word.substring(typed.length) + after, word: word);

  final likely = first.where(fits).firstOrNull;
  if (likely != null) return found(likely);
  final word = words.where(fits).firstOrNull;
  for (final name in names.where(fits)) {
    if (words.contains(name)) {
      if (isAlmost(word!) || isAlmost(name)) continue;
    } else if (isAlmost(name) && typed.length < 3) {
      continue;
    }
    return found(name);
  }
  return word == null ? null : found(word);
}

List<String> _scopesAt(List<Token> tokens, int column) {
  for (final token in tokens) {
    if (token.end > column) {
      return token.start <= column ? token.scopes : const [];
    }
  }
  return const [];
}

bool _hasScope(List<String> scopes, String name) =>
    scopes.any((scope) => scope.startsWith(name));
