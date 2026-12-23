import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/compiled_grammar.dart';
import 'package:phone_ide/highlighting/engine/grammar.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';

CompiledGrammar _load(String path) {
  final json = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  final grammar = Grammar.fromJson(json);
  late final CompiledGrammar compiled;
  compiled = CompiledGrammar.compile(
    grammar,
    _DeferredRepository(() => compiled),
  );
  return compiled;
}

class _DeferredRepository implements GrammarRepository {
  _DeferredRepository(this._self);
  final CompiledGrammar Function() _self;
  @override
  CompiledGrammar? byScopeName(String scopeName) =>
      scopeName == _self().scopeName ? _self() : null;
}

List<String> _scopesAt(List<Token> tokens, int offset) {
  for (final token in tokens) {
    if (offset >= token.start && offset < token.end) return token.scopes;
  }
  return const [];
}

void main() {
  test('CSS: selector, property and string get distinct scopes', () {
    final grammar = _load('assets/grammars/css.json');
    final result = tokenizeLine(grammar, 'body { color: "red"; }', TokenizerState.empty);
    final text = 'body { color: "red"; }';

    final selectorScopes = _scopesAt(result.tokens, text.indexOf('body'));
    final propertyScopes = _scopesAt(result.tokens, text.indexOf('color'));
    final stringScopes = _scopesAt(result.tokens, text.indexOf('"red"') + 1);

    expect(selectorScopes.any((s) => s.contains('selector')), isTrue,
        reason: 'selector scopes: $selectorScopes');
    expect(propertyScopes.any((s) => s.contains('property-name')), isTrue,
        reason: 'property scopes: $propertyScopes');
    expect(stringScopes.any((s) => s.contains('string')), isTrue,
        reason: 'string scopes: $stringScopes');
  });

  test('JS: a comment does not get keyword-colored even if it contains one', () {
    final grammar = _load('assets/grammars/javascript.json');
    final text = '// if this were code it would be a keyword';
    final result = tokenizeLine(grammar, text, TokenizerState.empty);
    final ifScopes = _scopesAt(result.tokens, text.indexOf('if'));
    expect(ifScopes.any((s) => s.contains('comment')), isTrue, reason: '$ifScopes');
    expect(ifScopes.any((s) => s.contains('keyword')), isFalse, reason: '$ifScopes');
  });

  test('JS: multi-line block comment persists tokenizer state across lines', () {
    final grammar = _load('assets/grammars/javascript.json');
    final first = tokenizeLine(grammar, '/* start', TokenizerState.empty);
    expect(first.endState.frames, isNotEmpty);

    final second = tokenizeLine(grammar, 'still a comment const', first.endState);
    final constScopes = _scopesAt(second.tokens, 'still a comment const'.indexOf('const'));
    expect(constScopes.any((s) => s.contains('comment')), isTrue, reason: '$constScopes');

    final third = tokenizeLine(grammar, 'end */ const x = 1;', second.endState);
    expect(third.endState.frames, isEmpty);
    final xScopes = _scopesAt(third.tokens, 'end */ const x = 1;'.indexOf('const'));
    // `const` is TextMate's "storage.modifier", not "keyword" -- this just
    // confirms it's colored as code again, not still inside the comment.
    expect(xScopes.any((s) => s.contains('storage') || s.contains('keyword')), isTrue,
        reason: '$xScopes');
    expect(xScopes.any((s) => s.contains('comment')), isFalse, reason: '$xScopes');
  });

  test('Python: a string containing "def" does not get keyword-colored', () {
    final grammar = _load('assets/grammars/python.json');
    final text = 'x = "def not a keyword"';
    final result = tokenizeLine(grammar, text, TokenizerState.empty);
    final defScopes = _scopesAt(result.tokens, text.indexOf('def'));
    expect(defScopes.any((s) => s.contains('string')), isTrue, reason: '$defScopes');
    expect(defScopes.any((s) => s.contains('keyword')), isFalse, reason: '$defScopes');
  });

  test('TypeScript loads and tokenizes a basic declaration', () {
    final grammar = _load('assets/grammars/typescript.json');
    final text = 'const x: number = 1;';
    final result = tokenizeLine(grammar, text, TokenizerState.empty);
    final constScopes = _scopesAt(result.tokens, text.indexOf('const'));
    expect(constScopes, isNotEmpty);
  });

  test('TSX loads and tokenizes a JSX element', () {
    final grammar = _load('assets/grammars/tsx.json');
    final text = 'const el = <div className="x">hi</div>;';
    final result = tokenizeLine(grammar, text, TokenizerState.empty);
    final tagScopes = _scopesAt(result.tokens, text.indexOf('div'));
    expect(tagScopes, isNotEmpty, reason: 'div tag should have scopes');
  });

  test('HTML embeds CSS inside a <style> block via a real begin/end region', () {
    final cssCompiled = _load('assets/grammars/css.json');
    final jsCompiled = _load('assets/grammars/javascript.json');
    final htmlJson =
        jsonDecode(File('assets/grammars/html.json').readAsStringSync()) as Map<String, Object?>;
    final htmlGrammar = Grammar.fromJson(htmlJson);
    late final CompiledGrammar htmlCompiled;
    final repo = _MultiRepository({
      'source.css': cssCompiled,
      'source.js': jsCompiled,
    }, () => htmlCompiled);
    htmlCompiled = CompiledGrammar.compile(htmlGrammar, repo);

    const lines = [
      '<style>',
      'h1 { color: red; }',
      '</style>',
    ];
    var state = TokenizerState.empty;
    List<Token> styleLineTokens = const [];
    for (final line in lines) {
      final result = tokenizeLine(htmlCompiled, line, state);
      state = result.endState;
      if (line.contains('color')) styleLineTokens = result.tokens;
    }
    final colorScopes = _scopesAt(styleLineTokens, lines[1].indexOf('color'));
    expect(colorScopes.any((s) => s.contains('property-name')), isTrue,
        reason: 'expected CSS property scope inside <style>, got $colorScopes');
  });
}

class _MultiRepository implements GrammarRepository {
  _MultiRepository(this._byScope, this._self);
  final Map<String, CompiledGrammar> _byScope;
  final CompiledGrammar Function() _self;

  @override
  CompiledGrammar? byScopeName(String scopeName) {
    if (scopeName == _self().scopeName) return _self();
    return _byScope[scopeName];
  }
}
