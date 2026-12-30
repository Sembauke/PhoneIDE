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
final _beforeClass = RegExp(r'\b(?:new|instanceof|extends)\s+$');
final _beforeType = RegExp(r'(?:[:,\[|(]|->)\s*$');
final _pythonClass = RegExp(r'^\s*class\s|\bexcept\b|@$');

/// A function is given to one of these, and not called.
final _handler = RegExp(r'on\w+\s*=\s*\{?\s*(?:[\w$]+\.)*$');
final _callback = RegExp(
    r'(?:\b(?:setTimeout|setInterval|map|filter|forEach|then|catch|finally'
    r'|sort|reduce|some|every|find|findIndex|requestAnimationFrame|useEffect)'
    r'\(|\bkey\s*=|\btypeof|\bexport(?:\s+default)?|\bexports\s*=)\s*$');
final _importedModule = RegExp(r'^\s*import\s+(\w+)\s*(?:#.*)?$');
final _pythonImport = RegExp(r'^\s*from\s+([\w.]+)\s+import\s');
final _pythonPackage = RegExp(r'^\s*(?:import|from)\s+[\w.,\s]*\.$');
final _method = RegExp(r'^\s+(?:async\s+)?def\s+$');
final _pythonLoop = RegExp(r'(?:^|\W)for\s+(?:\w+\s*,\s*)*$');

final _openingTag = RegExp(r'<([a-zA-Z][\w.-]*)$');
final _insideTag = RegExp(r'<([a-zA-Z][\w.-]*)\s[^<]*$');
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
  final name = LanguageRegistry.canonicalizeLanguage(language);
  final main = _languages[name];
  if (main == null) return null;
  final isTypeScript = name == 'typescript' || name == 'tsx';
  return _Suggester(main, isTypeScript, lines, tokens, line, column).suggest();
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
      final found = _suggestMember(typed, object[1], language);
      return found == null
          ? null
          : _withPunctuation(found, rest, language, isMember: true);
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
        words: words.where(fits).toList());
    return found == null
        ? null
        : _withPunctuation(found, rest, language, isMember: false);
  }

  /// Adds what always comes after [found]: a dot, or brackets with the cursor
  /// in between. These take long to type on a phone.
  Suggestion _withPunctuation(Suggestion found, String rest, _Language language,
      {required bool isMember}) {
    final word = found.word;
    final isPython = language == _Language.python;
    if (_needsDot(word, rest, isPython, isMember)) {
      return Suggestion('${found.text}.', word: word);
    }
    if (!isPython && !isMember && javaScriptBlocks.contains(word)) {
      return Suggestion('${found.text} ()',
          caret: found.text.length + 2, word: word);
    }
    if (isPython && word == 'super') {
      return Suggestion('${found.text}().', word: word);
    }
    if (!_isCalled(word, rest, isPython, isMember)) return found;
    final takesNothing = isMember
        ? (isPython ? pythonWithoutValues : javaScriptWithoutValues)
            .contains(word)
        : lines.any(RegExp('(?:function|def)\\s+${RegExp.escape(word)}'
                r'\s*\(\s*\)')
            .hasMatch);
    return Suggestion('${found.text}()',
        caret: found.text.length + (takesNothing ? 2 : 1), word: word);
  }

  /// Whether [word] is of no use without one of its members.
  bool _needsDot(String word, String rest, bool isPython, bool isMember) {
    if (isMember) return !isPython && javaScriptMemberObjects.contains(word);
    if (isPython) {
      return word == 'self' ||
          pythonMembers.containsKey(word) &&
              lines.any((line) => _importedModule.firstMatch(line)?[1] == word);
    }
    return javaScriptObjects.contains(word) ||
        javaScriptClasses.contains(word) && !_beforeClass.hasMatch(rest);
  }

  /// Whether brackets come after [word]. Without them a function is passed on.
  bool _isCalled(String word, String rest, bool isPython, bool isMember) {
    if (_handler.hasMatch(rest)) return false;
    if (isMember) {
      if ((isPython ? pythonProperties : javaScriptProperties).contains(word)) {
        return false;
      }
      final members = isPython ? pythonMembers : javaScriptMembers;
      final object = _memberOf.firstMatch(rest)?[1];
      if (object == 'style') return word == 'setProperty';
      return (members[object] ?? members['']!).contains(word) ||
          _isFunction(word);
    }
    if (_callback.hasMatch(rest)) return false;
    if (!isPython) {
      if (_beforeClass.hasMatch(rest)) return rest.trimRight().endsWith('new');
      return javaScriptFunctions.contains(word) ||
          !javaScriptWords.contains(word) &&
              !rest.trimRight().endsWith(',') &&
              _isFunction(word);
    }
    if (word.endsWith('Error') || word == 'Exception') {
      return rest.trimRight().endsWith('raise');
    }
    if (pythonTypes.contains(word)) return !_beforeType.hasMatch(rest);
    return pythonFunctions.contains(word) ||
        !pythonWords.contains(word) &&
            !rest.trimRight().endsWith(',') &&
            !_pythonClass.hasMatch(rest) &&
            _isFunction(word);
  }

  bool _isFunction(String word) {
    final name = RegExp.escape(word);
    final isFunction = RegExp('(?<![\\w\$])$name\\('
        '|function\\*?\\s+$name\\s*\\('
        '|^\\s*class $name:'
        '|(?<![\\w\$])$name\\s*=\\s*(?:async\\s*)?'
        r'(?:function\b|\([^()]*\)\s*=>|[\w$]+\s*=>)');
    return lines
        .any((line) => line.contains(word) && isFunction.hasMatch(line));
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
          shortest: 1);
    }
    // What isn't known of a known object is better left out than guessed.
    final known = members[object];
    return known != null
        ? _pick(typed, words: known, shortest: 1)
        : _pick(typed,
            names: _namesIn(language, members: true),
            words: members['']!,
            shortest: 1);
  }

  Suggestion? _suggestAttribute() {
    final typed = _attribute.firstMatch(' ${before.trimLeft()}')?[1];
    if (typed == null) return null;
    final isHtml = main == _Language.html;
    final tag = _insideTag.firstMatch(before)?[1];
    final found = _pick(typed,
        first: isHtml ? htmlAttributesOf[tag] ?? const [] : const [],
        words: isHtml ? htmlAttributes : jsxAttributes);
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
/// is being typed, and not a longer one that starts the same.
Suggestion? _pick(String? typed,
    {List<String> first = const [],
    Iterable<String> names = const [],
    List<String> words = const [],
    int shortest = 2,
    String after = ''}) {
  if (typed == null || typed.length < shortest) return null;
  if (first.contains(typed) || words.contains(typed)) return null;
  bool fits(String word) => word.startsWith(typed);
  bool isAlmost(String word) => word.length < typed.length + _least;
  Suggestion? found(String word) => isAlmost(word)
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
