/// Guesses the rest of the word that is being typed, from the names that are
/// already in the document and the words of its language.
library;

import '../highlighting/engine/language_registry.dart';
import '../highlighting/engine/tokenizer.dart';
import 'suggestion_words.dart';

class Suggestion {
  const Suggestion(this.text, {int? caret}) : caret = caret ?? text.length;

  /// What to add at the cursor.
  final String text;

  /// Where in [text] the cursor goes: before a closing tag, for example.
  final int caret;
}

enum _Language { html, css, javascript, python }

final _name = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*', unicode: true);
final _cssName = RegExp(r'-{0,2}[a-zA-Z_][\w-]*');
final _nameBefore = RegExp(r'[\p{L}_$][\p{L}\p{N}_$]*$', unicode: true);
final _cssNameBefore = RegExp(r'-{0,2}[a-zA-Z_][\w-]*$');

/// What may come after the cursor: only what closes something.
final _closers = RegExp(r'''^[\s)\]}>"'`;,:]*$''');

/// A name after one of these is a new one, which can't be guessed.
final _declares = RegExp(
    r'(?:^|[^\w$.])(?:const|let|var|function\*?|class|def|as|interface|type|enum)\s+$');
final _memberOf = RegExp(
    r'(?:([\p{L}_$][\p{L}\p{N}_$]*)|[)\]"' "'" r'`])\s*\??\.$',
    unicode: true);
final _tagName = RegExp(r'</?([a-zA-Z][\w-]*)$');
final _attribute = RegExp(r'<[a-zA-Z][\w-]*(?:\s[^<>]*)?\s([a-zA-Z-]+)$');
final _cssProperty = RegExp(r'(?:^|[{;])\s*([\w-]+)$');
final _cssValue = RegExp(r'(?:^|[{;\s])([\w-]+)\s*:[^;{}]*$');
final _tag = RegExp(
    r'<!--.*?(?:-->|$)|<(script|style)\b[^>]*>.*?</\1\s*>|<(/?)([a-zA-Z][\w-]*)((?:"[^"]*"|'
    "'[^']*'"
    r'|=>|[^<>"'
    "'"
    r'])*)>',
    dotAll: true);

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

  late final String before = lines[line].substring(0, column);
  late final String after = lines[line].substring(column);

  Suggestion? suggest() {
    if (column == 0 || !_closers.hasMatch(after)) return null;
    final scopes = _scopesAt(tokens[line], column - 1);
    final language = _languageOf(scopes);

    final inTags = language == _Language.html ||
        scopes.any((scope) =>
            scope.startsWith('meta.tag') || scope.startsWith('meta.jsx'));
    if (inTags && !_isComment(scopes)) {
      final tag = _suggestTag();
      if (tag != null) return tag;
    }
    if (language == null) return null;

    switch (language) {
      case _Language.html:
        return _first(_attribute.firstMatch(before)?[1], htmlAttributes,
            after: '=""', caretBack: 1);
      case _Language.css:
        return _suggestCss(scopes);
      case _Language.javascript:
      case _Language.python:
        final typed = _nameBefore.firstMatch(before)?[0];
        if (typed == null) return null;
        final rest = before.substring(0, before.length - typed.length);
        if (_declares.hasMatch(rest)) return null;
        final isPython = language == _Language.python;
        final object = _memberOf.firstMatch(rest);
        if (object != null) {
          final members = isPython ? pythonMembers : javaScriptMembers;
          return _first(typed, members[object[1]] ?? const [], shortest: 1) ??
              _first(typed, _namesIn(language, true), shortest: 1) ??
              _first(typed, members[''] ?? const [], shortest: 1);
        }
        final words = isPython ? pythonWords : javaScriptWords;
        if (words.contains(typed)) return null;
        return _first(typed, _namesIn(language, false)) ?? _first(typed, words);
    }
  }

  Suggestion? _suggestCss(List<String> scopes) {
    final value = _cssValue.firstMatch(before);
    final typed = _cssNameBefore.firstMatch(before)?[0];
    if (value != null && scopes.any((scope) => scope.contains('property'))) {
      if (typed != null && typed.startsWith('--')) {
        return _first(typed, _namesIn(_Language.css, false), shortest: 3);
      }
      return _first(typed, [...?cssValues[value[1]], ...cssCommonValues]);
    }
    if (!scopes.any((scope) => scope.startsWith('meta.property-list'))) {
      return null;
    }
    final property = _cssProperty.firstMatch(before)?[1];
    return before.trimRight().endsWith(':')
        ? null
        : _first(property, cssProperties, after: ': ');
  }

  /// The rest of the name of a tag, or the tag that closes the open one.
  Suggestion? _suggestTag() {
    final isClosing = before.endsWith('</');
    if (isClosing || before.endsWith('>') && !before.endsWith('=>')) {
      final above = [...lines.take(line), before].join('\n');
      final open = <String>[];
      var last = 0;
      for (final tag in _tag.allMatches(above)) {
        final name = tag[3];
        last = tag.end;
        if (name == null || htmlVoidTags.contains(name)) continue;
        if (tag[2]!.isEmpty) {
          if (!tag[4]!.endsWith('/')) open.add(name);
        } else {
          final at = open.lastIndexOf(name);
          if (at >= 0) open.length = at;
        }
        if (!isClosing && last == above.length && tag[2]!.isNotEmpty) {
          return null;
        }
      }
      if (open.isEmpty) return null;
      if (isClosing) {
        return Suggestion(after.startsWith('>') ? open.last : '${open.last}>');
      }
      // Right after a tag was opened, unless what closes it is there already.
      if (last != above.length || after.trim().isNotEmpty) return null;
      final opened = RegExp('<${open.last}(?![\\w-])');
      final closed = RegExp('</${open.last}(?![\\w-])');
      final all = lines.join('\n');
      return opened.allMatches(all).length > closed.allMatches(all).length
          ? Suggestion('</${open.last}>', caret: 0)
          : null;
    }
    final name = _tagName.firstMatch(before);
    return name == null ? null : _first(name[1], htmlTags);
  }

  /// The names in the document that are written in [language], those that were
  /// used last before the cursor first.
  Iterable<String> _namesIn(_Language language, bool members) {
    final isCss = language == _Language.css;
    final languages = Map<List<String>, bool>.identity();
    bool isCode(List<String> scopes) =>
        languages[scopes] ??= _languageOf(scopes) == language;

    Iterable<String> namesOn(int index, {int? before}) {
      final text = lines[index];
      final found = <String>[];
      for (final match in (isCss ? _cssName : _name).allMatches(text)) {
        if (before != null && match.end >= before) break;
        if (!isCode(_scopesAt(tokens[index], match.start))) continue;
        final isMember = match.start > 0 && text[match.start - 1] == '.';
        final isKey = text.startsWith(':', match.end);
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

/// The first of [words] that goes on from [typed].
Suggestion? _first(String? typed, Iterable<String> words,
    {int shortest = 2, String after = '', int caretBack = 0}) {
  if (typed == null || typed.length < shortest) return null;
  for (final word in words) {
    if (word.length >= typed.length + _least && word.startsWith(typed)) {
      final text = word.substring(typed.length) + after;
      return Suggestion(text, caret: text.length - caretBack);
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

bool _isComment(List<String> scopes) =>
    scopes.any((scope) => scope.startsWith('comment'));
