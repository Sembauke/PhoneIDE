import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/language_registry.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';

/// Every expected scope here is what VS Code's own engine produces for the
/// same text with the same grammar.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messages = <String>[];
  final registry = LanguageRegistry(logger: messages.add);
  setUpAll(registry.initialize);

  /// The innermost scope of the first occurrence of each key, by line.
  void expectScopes(String code, Map<String, String?> expected,
      {String language = 'css'}) {
    final grammar = registry.grammarForLanguage(language)!;
    final found = <String, String?>{};
    var state = TokenizerState.empty;
    for (final line in code.split('\n')) {
      final result = tokenizeLine(grammar, line, state);
      state = result.endState;
      for (final text in expected.keys) {
        final index = line.indexOf(text);
        if (index == -1 || found.containsKey(text)) continue;
        final token = result.tokens
            .firstWhere((t) => t.start <= index && index < t.end);
        found[text] = token.scopes.isEmpty ? null : token.scopes.last;
      }
    }
    expect(found, expected);
  }

  test('every pattern compiles', () {
    // Patterns compile when first reached, so reach a lot of them.
    final grammar = registry.grammarForLanguage('css')!;
    var state = TokenizerState.empty;
    for (final line in _everyFeature.split('\n')) {
      state = tokenizeLine(grammar, line, state).endState;
    }
    expect(state, TokenizerState.empty);
    expect(messages.where((m) => m.contains('source.css')), isEmpty);
  });

  test('flex, grid, functions and custom properties', () {
    expectScopes('''
.a {
  --main: #0a0a23;
  display: flex;
  color: var(--main);
  place-items: center;
  grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
}''', {
      '--main': 'variable.css',
      'flex': 'support.constant.property-value.css',
      'var': 'support.function.misc.css',
      'place-items': 'support.type.property-name.css',
      'center': 'support.constant.property-value.css',
      'grid-template-columns': 'support.type.property-name.css',
      'repeat': 'support.function.misc.css',
      'auto-fit': 'support.constant.property-value.css',
      'minmax': 'support.function.misc.css',
      '1fr': 'constant.numeric.css',
    });
  });

  test('units and font names ignore case', () {
    expectScopes('a { width: 10PX; font-family: Arial, GEORGIA, serif }', {
      'PX': 'keyword.other.unit.px.css',
      'Arial': 'support.constant.font-name.css',
      'GEORGIA': 'support.constant.font-name.css',
      'serif': 'support.constant.font-name.css',
    });
  });

  test('at-rules end where they should', () {
    expectScopes('''
@charset "utf-8";
@import url("theme.css");
@media screen and (max-width: 600px) { .b { color: red } }
@keyframes spin { from { opacity: 0 } 50% { opacity: 1 } }
@supports (display: grid) { .c { gap: 1px } }
.after { color: blue }''', {
      'charset': 'keyword.control.at-rule.charset.css',
      '"utf-8"': 'punctuation.definition.string.begin.css',
      'import': 'keyword.control.at-rule.import.css',
      'media': 'keyword.control.at-rule.media.css',
      'and': 'keyword.operator.logical.and.media.css',
      'max-width': 'support.type.property-name.media.css',
      'red': 'support.constant.color.w3c-standard-color-name.css',
      'keyframes': 'keyword.control.at-rule.keyframes.css',
      'spin': 'variable.parameter.keyframe-list.css',
      'from': 'entity.other.keyframe-offset.css',
      'supports': 'keyword.control.at-rule.supports.css',
      'gap': 'support.type.property-name.css',
      'after': 'entity.other.attribute-name.class.css',
      'blue': 'support.constant.color.w3c-standard-color-name.css',
    });
  });

  test('CSS in a style tag', () {
    expectScopes('''
<style>
  .card { display: grid; color: tomato }
</style>
<p>text</p>''', {
      'card': 'entity.other.attribute-name.class.css',
      'grid': 'support.constant.property-value.css',
      'tomato': 'support.constant.color.w3c-extended-color-name.css',
      'text': null,
    }, language: 'html');
  });

  test('a half-typed rule colors the ones after it once it is closed', () {
    expectScopes('.a { color: \n}\n.b { width: 1px }', {
      'b': 'entity.other.attribute-name.class.css',
      'width': 'support.type.property-name.css',
    });
  });

  test('the grammar file is the one its attribution describes', () {
    expect(File('assets/grammars/css.json').readAsStringSync(),
        contains('microsoft/vscode-css'));
  });
}

const _everyFeature = '''
@charset "utf-8";
@import url("theme.css") screen;
@namespace svg url(http://www.w3.org/2000/svg);
@font-face { font-family: "Lato"; src: url(a.woff2) format("woff2"); unicode-range: U+0025-00FF; }
@page :first { margin: 1in; }
@counter-style thumbs { system: cyclic; }
@media only screen and (min-width: 1px), print { a { color: red } }
@supports (display: grid) and (not (display: inline-grid)) { a { float: none } }
@keyframes spin { from { opacity: 0 } 50% { opacity: .5 } to { opacity: 1 } }
@layer base { html { box-sizing: border-box } }
a[href^="https"], input[type='text' i], li:nth-child(2n+1), p:not(.x), *::before, #id > b ~ i + u { color: #FFF }
user-card, svg|a, .caf\\e9 { content: "\\201C\\"x"; font: bold 12px/1.4 Arial, sans-serif }
.f { width: calc(100% - 20px); color: rgb(1 2 3 / 50%); transform: rotate(3deg) translateX(1px) }
.g { background: linear-gradient(to right, #111 0%, tomato 100%), url(img/a.png) no-repeat }
.h { transition: all .3s cubic-bezier(.1, .7, 1, .1), top 1s steps(2, end); clip-path: circle(50% at 0 0) }
.i { -webkit-box-shadow: 0 0 5px red !important; --x: { }; }
/* comment */''';
