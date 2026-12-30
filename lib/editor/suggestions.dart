/// Guesses the rest of the word that is being typed, from the names that are
/// already in the document and the words of its language.
library;

import 'dart:math' as math;

import '../highlighting/engine/language_registry.dart';
import '../highlighting/engine/tokenizer.dart';
import 'suggestion_words.dart';

class Suggestion {
  const Suggestion(this.text, {int? caret, String? word})
      : caret = caret ?? text.length,
        word = word ?? text;

  /// What to add at the cursor.
  final String text;

  /// Where in [text] the cursor goes: before a closing tag, for example.
  final int caret;

  /// The whole word, with what was typed of it already.
  final String word;
}

enum _Language { html, css, javascript, python }

final _name = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*', unicode: true);
final _cssName = RegExp(r'-{0,2}[a-zA-Z_][\w-]*');
final _nameBefore = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*$', unicode: true);

/// Not the unit of a number or a part of a color.
final _cssNameBefore = RegExp(r'(?<![\w#.-])-{0,2}[a-zA-Z_][\w-]*$');

/// What may come after the cursor: only what closes something.
final _closers = RegExp(r'''^[\s)\]}>"'`;,:]*$''');

/// A name after one of these is a new one, which can't be guessed.
final _declares = RegExp(
    r'(?:^|[^\w$.])(?:const|let|var|function\*?|class|def|as|interface|type|enum)\s+$');
final _newParameter = RegExp(
    r'(?:^|[^\w$.])(?:def\s+\w+|function\*?\s*[\w$]*)\s*\((?:.*,)?\s*(?:\*{1,2}|\.{3})?$');
final _memberOf = RegExp(
    r'(?:([\p{L}_$][\p{L}\p{N}_$]*)|[)\]}"' "'" r'`]|^)\s*\??\.$',
    unicode: true);

/// A `/` that can't divide starts a regular expression.
final _inRegex = RegExp(r'(?:^|[=(,:\[!&|?;{}]|\breturn)\s*/(?:[^/\\]|\\.)*$');
final _pythonModule =
    RegExp(r'^\s*(?:import|from)\s+(?:[\w.]+(?:\s+as\s+\w+)?\s*,\s*)*$');
final _pythonImport = RegExp(r'^\s*from\s+([\w.]+)\s+import\s');
final _pythonPackage = RegExp(r'^\s*(?:import|from)\s+[\w.,\s]*\.$');
final _pythonLoop = RegExp(r'(?:^|\W)for\s+(?:\w+\s*,\s*)*$');

final _openingTag = RegExp(r'<([a-zA-Z][\w.-]*)$');
final _closingTag = RegExp(r'</([\w.-]*)$');
final _attribute = RegExp(r'\s([a-zA-Z-]+)$');
final _cssProperty = RegExp(r'(?:^|[{;])\s*([\w-]+)$');
final _cssValue = RegExp(r'^\s*([\w-]+)\s*:', multiLine: true);
final _cssFunction = RegExp(r'([\w-]*)\((?:[^()]|\([^()]*\))*$');

/// The fewest characters worth a tap.
const _least = 2;

/// Suggests how to go on at [column] of [line], or null if there is no good
/// guess. [tokens] are what the highlighter found in each of [lines], for a
/// document in [language].
Suggestion? suggestAt(String language, List<String> lines,
    List<List<Token>> tokens, int line, int column) {
  final main = _languages[LanguageRegistry.canonicalizeLanguage(language)];
  if (main == null) return null;
  return _Suggester(main, lines, tokens, line, column).suggest();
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
  _Suggester(this.main, this.lines, this.tokens, this.line, this.column);

  final _Language main;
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
        return _pick(_openingTag.firstMatch(before)?[1], words: htmlTags);
      case _Language.css:
        return _suggestCss(scopes);
      case _Language.javascript:
        final tag = _openingTag.firstMatch(before)?[1];
        if (isTag && tag != null) {
          return _pick(tag, words: htmlTags, names: _typeNames());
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
    final members = isPython ? pythonMembers : javaScriptMembers;
    if (isPython) {
      if (_pythonModule.hasMatch(rest)) {
        return _pick(typed, words: pythonModules);
      }
      if (_pythonPackage.hasMatch(rest)) return null;
      final module = _pythonImport.firstMatch(rest)?[1];
      if (module != null && !_declares.hasMatch(rest)) {
        return _pick(typed, words: members[module] ?? const []);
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
    if (scopes.any((scope) =>
        scope.startsWith('variable.parameter') ||
        scope.startsWith('meta.definition') ||
        scope.startsWith('variable.object.property'))) {
      return null;
    }

    final object = _memberOf.firstMatch(rest);
    if (object != null) {
      final isOwn = object[1] == 'this' || object[1] == 'self';
      return _pick(typed,
          first: members[object[1]] ?? const [],
          names: _namesIn(language, members: true),
          words: isOwn ? const [] : members['']!,
          shortest: 1);
    }
    if (_hasScope(scopes, 'meta.type')) {
      return _pick(typed, words: typeScriptTypes, names: _typeNames());
    }
    return _pick(typed,
        names: _namesIn(language),
        words: isPython ? pythonWords : javaScriptWords);
  }

  Suggestion? _suggestAttribute() {
    final typed = _attribute.firstMatch(' ${before.trimLeft()}')?[1];
    if (typed == null) return null;
    final isHtml = main == _Language.html;
    final found = _pick(typed, words: isHtml ? htmlAttributes : jsxAttributes);
    if (found == null || htmlFlags.contains(found.word.toLowerCase())) {
      return found;
    }
    if (found.word.endsWith('-') || after.trimLeft().startsWith('=')) {
      return found;
    }
    final isCode = !isHtml && jsxCodeAttribute.hasMatch(found.word);
    return Suggestion('${found.text}${isCode ? '={}' : '=""'}',
        caret: found.text.length + 2, word: found.word);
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

    // A value can go on over several lines.
    var declaration = before;
    for (var i = line - 1;
        i >= 0 && line - i < 20 && !declaration.contains(RegExp('[;{}]'));
        i--) {
      declaration = '${lines[i]}\n$declaration';
    }
    declaration =
        declaration.substring(declaration.lastIndexOf(RegExp('[;{}]')) + 1);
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
    if (after.trim().isNotEmpty) return null;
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
            if (found.startsWith('/') || htmlVoidTags.contains(name)) continue;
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
        final isMember = text.startsWith('.', math.max(match.start - 1, 0)) &&
            !text.startsWith('...', math.max(match.start - 3, 0));
        // Not the `else:` or `default:` that starts a block.
        final isKey = members &&
            text.startsWith(':', match.end) &&
            !keywords.contains(match[0]) &&
            (language == _Language.javascript ||
                text.substring(0, match.start).trim().isEmpty);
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
Suggestion? _pick(String? typed,
    {Iterable<String> first = const [],
    Iterable<String> names = const [],
    List<String> words = const [],
    int shortest = 2,
    String after = ''}) {
  if (typed == null || typed.length < shortest) return null;
  // A word that is complete, or that only misses its last letter, is more
  // likely than a longer one that starts the same.
  bool isAlmost(String word) =>
      word.length < typed.length + _least && word.startsWith(typed);
  if (first.contains(typed) || words.contains(typed)) return null;
  final almost = first.any(isAlmost) || words.any(isAlmost);
  for (final list in [first, names, words]) {
    if (almost && !identical(list, names)) continue;
    for (final word in list) {
      if (!word.startsWith(typed)) continue;
      if (almost && (first.contains(word) || words.contains(word))) continue;
      if (isAlmost(word)) return null;
      return Suggestion(word.substring(typed.length) + after, word: word);
    }
  }
  return null;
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
