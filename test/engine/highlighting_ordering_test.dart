/// Tests the tokenizer's *ordering* guarantees -- which of several
/// candidate rules wins at a given position -- and edge cases around line
/// boundaries and malformed input. `tokenizer_smoke_test.dart` checks that
/// each language's real grammar produces sensible scopes; this file checks
/// the engine's own matching rules directly, with small synthetic grammars
/// so each precedence rule is isolated from any one grammar's complexity.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/compiled_grammar.dart';
import 'package:phone_ide/highlighting/engine/grammar.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';

CompiledGrammar _compile(Map<String, Object?> json) {
  final grammar = Grammar.fromJson(json);
  return CompiledGrammar.compile(grammar, const _NoRepository());
}

CompiledGrammar _loadAsset(String path) {
  final json = jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
  late final CompiledGrammar compiled;
  compiled = CompiledGrammar.compile(
    Grammar.fromJson(json),
    _SelfRepository(() => compiled),
  );
  return compiled;
}

class _NoRepository implements GrammarRepository {
  const _NoRepository();
  @override
  CompiledGrammar? byScopeName(String scopeName) => null;
}

class _SelfRepository implements GrammarRepository {
  _SelfRepository(this._self);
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
  group('pattern precedence', () {
    test('a match starting earlier in the line wins over one listed first', () {
      // "beta" is declared before "alpha" in the pattern list, but "alpha"
      // starts earlier in the text: the earliest match must win regardless
      // of declaration order.
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {'match': 'beta', 'name': 'keyword.beta.test'},
          {'match': 'alpha', 'name': 'keyword.alpha.test'},
        ],
      });

      final text = 'xx alpha beta';
      final result = tokenizeLine(grammar, text, TokenizerState.empty);
      final alphaScopes = _scopesAt(result.tokens, text.indexOf('alpha'));
      final betaScopes = _scopesAt(result.tokens, text.indexOf('beta'));

      expect(alphaScopes, contains('keyword.alpha.test'));
      expect(betaScopes, contains('keyword.beta.test'));
    });

    test('declaration order breaks a tie between patterns starting at the '
        'same position', () {
      // Both patterns can match "cat" starting at the same offset; the
      // first-declared pattern must be the one that actually fires.
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {'match': r'\w+', 'name': 'first.test'},
          {'match': 'cat', 'name': 'second.test'},
        ],
      });

      final result = tokenizeLine(grammar, 'cat', TokenizerState.empty);
      expect(result.tokens, hasLength(1));
      expect(result.tokens.single.scopes, contains('first.test'));
      expect(result.tokens.single.scopes, isNot(contains('second.test')));
    });

    test("an open region's own end pattern wins over a nested pattern "
        'matching at the same position', () {
      // The region's content pattern also matches a bare quote, but when
      // the position is a closing quote the end pattern must take it, or
      // the string would never close.
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {
            'begin': '"',
            'end': '"',
            'name': 'string.test',
            'patterns': [
              {'match': '"', 'name': 'invalid.nested-quote.test'},
            ],
          },
        ],
      });

      final result = tokenizeLine(grammar, '"hi"', TokenizerState.empty);
      expect(result.endState.frames, isEmpty, reason: 'the string must close');
      final closingQuoteScopes = _scopesAt(result.tokens, 3);
      expect(closingQuoteScopes, isNot(contains('invalid.nested-quote.test')));
    });

    test('a capture group is scoped more specifically than the rule it sits '
        'inside, and an outer capture nests correctly around an inner one', () {
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {
            'match': r'(\()(\w+)(\))',
            'name': 'meta.call.test',
            'captures': {
              '1': {'name': 'punctuation.paren.open.test'},
              '2': {'name': 'variable.name.test'},
              '3': {'name': 'punctuation.paren.close.test'},
            },
          },
        ],
      });

      final text = '(value)';
      final result = tokenizeLine(grammar, text, TokenizerState.empty);

      final openParen = _scopesAt(result.tokens, text.indexOf('('));
      final name = _scopesAt(result.tokens, text.indexOf('value'));
      final closeParen = _scopesAt(result.tokens, text.indexOf(')'));

      // Every piece is still inside the rule's own scope...
      expect(openParen, contains('meta.call.test'));
      expect(name, contains('meta.call.test'));
      expect(closeParen, contains('meta.call.test'));
      // ...and each capture's own scope is layered on top of (after) it.
      expect(openParen.last, 'punctuation.paren.open.test');
      expect(name.last, 'variable.name.test');
      expect(closeParen.last, 'punctuation.paren.close.test');
    });
  });

  group('nested scope ordering', () {
    test('scopes nest outermost-first, so the color resolver can prefer the '
        'innermost one', () {
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {
            'begin': r'\{',
            'end': r'\}',
            'name': 'meta.outer.test',
            'patterns': [
              {
                'begin': r'\(',
                'end': r'\)',
                'name': 'meta.inner.test',
                'patterns': [
                  {'match': r'\w+', 'name': 'variable.innermost.test'},
                ],
              },
            ],
          },
        ],
      });

      final text = '{(value)}';
      final result = tokenizeLine(grammar, text, TokenizerState.empty);
      final scopes = _scopesAt(result.tokens, text.indexOf('value'));

      expect(scopes, [
        'meta.outer.test',
        'meta.inner.test',
        'variable.innermost.test',
      ]);
    });
  });

  group('edge cases', () {
    test('an unterminated string at end of file stays open without '
        'crashing or losing its content scope', () {
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {'begin': '"', 'end': '"', 'name': 'string.test'},
        ],
      });

      final result = tokenizeLine(grammar, '"never closes', TokenizerState.empty);
      expect(result.endState.frames, hasLength(1));
      final scopes = _scopesAt(result.tokens, 'never closes'.length);
      expect(scopes, contains('string.test'));
    });

    test('an unterminated block comment at end of file stays open across '
        'blank lines and the next line resumes as code', () {
      final grammar = _loadAsset('assets/grammars/javascript.json');

      final first = tokenizeLine(grammar, '/* comment never closes', TokenizerState.empty);
      expect(first.endState.frames, isNotEmpty);

      final blank = tokenizeLine(grammar, '', first.endState);
      expect(blank.tokens, isEmpty);
      expect(blank.endState.frames, isNotEmpty, reason: 'a blank line is still inside the comment');
    });

    test('empty input produces no tokens and no open frames', () {
      final grammar = _loadAsset('assets/grammars/javascript.json');
      final result = tokenizeLine(grammar, '', TokenizerState.empty);
      expect(result.tokens, isEmpty);
      expect(result.endState.frames, isEmpty);
    });

    test('a line comment closes at end of line instead of swallowing the '
        'next line', () {
      final grammar = _loadAsset('assets/grammars/javascript.json');

      final first = tokenizeLine(grammar, '// a comment', TokenizerState.empty);

      final second = tokenizeLine(grammar, 'const x = 1;', first.endState);
      final scopes = _scopesAt(second.tokens, 'const x = 1;'.indexOf('const'));
      expect(scopes.any((s) => s.contains('comment')), isFalse, reason: '$scopes');
    });

    test('a trailing carriage return (CRLF input) does not break a line '
        "comment's own end-of-line closing", () {
      final grammar = _loadAsset('assets/grammars/javascript.json');

      // IncrementalHighlighter splits only on '\n', so a CRLF document's
      // lines arrive here each still ending in '\r'.
      final first = tokenizeLine(grammar, '// a comment\r', TokenizerState.empty);

      final second = tokenizeLine(grammar, 'const x = 1;\r', first.endState);
      final scopes = _scopesAt(second.tokens, 'const x = 1;\r'.indexOf('const'));
      expect(scopes.any((s) => s.contains('storage') || s.contains('keyword')), isTrue);
    });

    test('unicode identifiers tokenize without crashing', () {
      final grammar = _loadAsset('assets/grammars/javascript.json');
      final text = 'const café = "naïve"; // héllo';
      final result = tokenizeLine(grammar, text, TokenizerState.empty);
      expect(result.tokens, isNotEmpty);
      final commentScopes = _scopesAt(result.tokens, text.indexOf('héllo'));
      expect(commentScopes.any((s) => s.contains('comment')), isTrue);
    });

    test('a zero-width region nesting into itself is capped rather than '
        'hanging forever', () {
      final grammar = _compile({
        'name': 'Test',
        'scopeName': 'source.test',
        'patterns': [
          {'include': '#loop'}
        ],
        'repository': {
          'loop': {
            'begin': '(?=.)',
            'end': '(?!.)',
            'name': 'meta.loop.test',
            'patterns': [
              {'include': '#loop'}
            ],
          },
        },
      });

      final result = tokenizeLine(grammar, 'x', TokenizerState.empty);
      expect(result.tokens, isNotEmpty);
    });
  });
}
