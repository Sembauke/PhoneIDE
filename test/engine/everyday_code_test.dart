import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/compiled_grammar.dart';
import 'package:phone_ide/highlighting/engine/language_registry.dart';
import 'package:phone_ide/highlighting/engine/search_anchor.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ordinary code a learner would write, checked against the real grammars.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LanguageRegistry registry;
  setUpAll(() async {
    registry = LanguageRegistry(logger: (_) {});
    await registry.initialize();
  });

  List<Token> tokenize(String language, String line) => tokenizeLine(
        registry.grammarForLanguage(language)!,
        line,
        TokenizerState.empty,
      ).tokens;

  group('function expressions', () {
    for (final (language, code) in [
      ('javascript', 'const g = function(x) {};'),
      ('javascript', 'obj.run = function(x) {'),
      ('javascript', 'let o = { go: function(x) {} };'),
      ('javascript', 'const g = function named(x) {};'),
      ('javascript', 'const g = function* () {};'),
      ('html', '<script>const g = function(x) {};</script>'),
      ('typescript', 'const g = function(x: number) {};'),
      ('jsx', 'const g = function(x) {};'),
    ]) {
      test('$language: $code', () {
        expect(() => tokenize(language, code), returnsNormally);
      });
    }

    testWidgets('render in the editor', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Editor(
              options: EditorOptions(),
              defaultLanguage: 'js',
              defaultValue: 'const g = function(x) {};',
              path: 'function-expression.js',
            ),
          ),
        ));
        final state = tester.state<EditorState>(find.byType(Editor));
        while (state.isLoading) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
    });
  });

  test('every bundled pattern compiles', () async {
    final logs = <String>[];
    final registry = LanguageRegistry(logger: logs.add);
    await registry.initialize();
    for (final (language, code) in _samples) {
      tokenizeLine(
          registry.grammarForLanguage(language)!, code, TokenizerState.empty);
    }
    expect(logs.where((log) => log.contains('could not compile')), isEmpty);
    expect(logs.where((log) => log.contains('no repository entry')), isEmpty);
  });

  group('scopes', () {
    /// The innermost scope of the first occurrence of [text] in [code].
    String? scopeOf(String language, String code, String text) {
      final offset = code.indexOf(text);
      final token = tokenize(language, code)
          .firstWhere((t) => t.start <= offset && offset < t.end);
      return token.scopes.isEmpty ? null : token.scopes.last;
    }

    for (final (language, code, text, scope) in [
      (
        'javascript',
        'function add(a, b) {',
        'function',
        'storage.type.function.js'
      ),
      ('javascript', 'function add(a, b) {', 'add', 'entity.name.function.js'),
      (
        'javascript',
        'async function run() {}',
        'function',
        'storage.type.function.js'
      ),
      ('javascript', 'function foo', 'function', 'storage.type.function.js'),
      ('javascript', 'function foo', 'foo', 'entity.name.function.js'),
      (
        'javascript',
        'class A { static count = 0; }',
        'static',
        'storage.modifier.js'
      ),
      ('javascript', 'fetch(url);', 'fetch', 'entity.name.function.js'),
      ('javascript', 'console.log(x);', 'log', 'entity.name.function.js'),
      ('javascript', 'console.log(x);', 'console', 'variable.other.object.js'),
      ('javascript', 'fetch(url);', 'url', 'variable.other.readwrite.js'),
      ('javascript', 'const a = 1;', 'a =', 'variable.other.constant.js'),
      ('javascript', 'let b = 1;', 'b =', 'variable.other.readwrite.js'),
      (
        'javascript',
        'const greet = function(name) {',
        'greet',
        'entity.name.function.js'
      ),
      (
        'javascript',
        'const greet = function(name) {',
        'name',
        'variable.parameter.js'
      ),
      (
        'html',
        '<script>console.log(x)</script>',
        'console',
        'variable.other.object.js'
      ),
      (
        'javascript',
        r'const s = `a ${b + 1} c`;',
        '1',
        'constant.numeric.decimal.js',
      ),
      (
        'html',
        '<svg viewBox="0 0 1 1"></svg>',
        'viewBox',
        'entity.other.attribute-name.html',
      ),
      (
        'html',
        '<svg><circle r="1"/></svg>',
        'circle',
        'entity.name.tag.html',
      ),
      (
        'html',
        '<p onclick="go(1)">',
        '1',
        'constant.numeric.decimal.js',
      ),
    ]) {
      test('$language: $text in $code', () {
        expect(scopeOf(language, code, text), scope);
      });
    }

    // The text repeats, so where each part of the match is takes a second look.
    test('self-closing SVG shapes are tags', () {
      for (final shape in ['circle', 'path', 'rect']) {
        final code = '<svg><$shape x="1 1" y="1" /></svg>';
        final token = _tokenizeLines(registry.grammarForLanguage('html')!, code)
            .single
            .firstWhere((token) => token.start == code.indexOf(shape));
        expect(token.end, token.start + shape.length);
        expect(token.scopes.last, 'entity.name.tag.html');
      }
    });

    test('class names are types', () {
      const code = 'class Animal extends Base {';
      expect(scopeOf('javascript', code, 'Animal'), startsWith('entity.name.'));
      expect(scopeOf('javascript', code, 'Base'), startsWith('entity.other.'));
    });

    test('custom elements are not invalid', () {
      const code = '<my-card class="a">x</my-card>';
      expect(scopeOf('html', code, 'my-card'), isNot(startsWith('invalid')));
    });
  });

  group('long lines', () {
    for (final (language, code) in _samples) {
      test('$language cost grows in step with length', () {
        // Counting the characters searched, rather than timing it, keeps this from
        // depending on how fast, or busy, the machine is.
        int searched(int copies) {
          debugSearchedCharacters = 0;
          tokenize(language, code * copies);
          return debugSearchedCharacters;
        }

        final short = searched(10);
        final long = searched(100);
        expect(long, lessThan(short * 15));
      });
    }

    test('many declarations take about as long as other code', () {
      int time(String code) {
        final watch = Stopwatch()..start();
        tokenize('javascript', code * (120000 ~/ code.length));
        return watch.elapsedMicroseconds;
      }

      time('v1 = 1; ');
      // It took more than 30 times as long when every `=` read the whole line.
      expect(time('let v1 = 1; '), lessThan(time('v1 = 1; ') * 12));
    });

    test('an arrow at the end of the line', () {
      String scopeOfLast(String line, String text) => tokenize('javascript', line)
          .lastWhere((t) => line.substring(t.start, t.end).trim() == text)
          .scopes
          .join(' ');

      // Only the `=` of the arrow itself and those after it start a value.
      expect(scopeOfLast('let a = 1, b = (c) => {', '1'), contains('numeric'));
      expect(scopeOfLast('let a = 1, b = (c) =>', '=>'),
          contains('storage.type.function.arrow'));
      expect(scopeOfLast('let a = 1, b = (c) =>  ', '=>'),
          contains('storage.type.function.arrow'));
    });
  });

  group('unfinished code never hangs', () {
    // Some rules open and close each other without consuming anything until
    // the code they're waiting for is complete.
    test('a closing style tag being typed', () {
      final result = _tokenizeLines(
          registry.grammarForLanguage('html')!, '<style>\na {}\n</style');
      expect(result, hasLength(3));
    });

    for (final (language, code) in [
      ..._samples,
      ('html', '<style>\n.a { color: red }\n</style>\n<script>\nf()\n</script>'),
      ('typescript', 'import { a } from "./b";\nexport type A<T> = { b: T }'),
      ('javascript', 'import { a } from "./b";\nexport default () => <p>a</p>'),
      ('css', '@media (min-width: 1px) {\n.a::before { content: "b" }\n}'),
    ]) {
      test('$language typed one character at a time: $code', () {
        final grammar = registry.grammarForLanguage(language)!;
        for (var length = 1; length <= code.length; length++) {
          _tokenizeLines(grammar, code.substring(0, length));
        }
      });
    }
  });

  test('tokens never split a surrogate pair', () {
    const lines = ['`<<édiv=>', 'é', '<🎉"/di<:\${v:>v>fo"(>🎉', '🎉🎉 <🎉>'];
    for (final language in LanguageRegistry.supportedLanguages) {
      final grammar = registry.grammarForLanguage(language)!;
      var state = TokenizerState.empty;
      for (final line in lines) {
        final result = tokenizeLine(grammar, line, state);
        state = result.endState;
        for (final token in result.tokens) {
          expect(line.codeUnitAt(token.start) & 0xFC00, isNot(0xDC00),
              reason: '$language: $line');
        }
      }
    }
  });
}

List<List<Token>> _tokenizeLines(CompiledGrammar grammar, String code) {
  var state = TokenizerState.empty;
  final lines = <List<Token>>[];
  for (final line in code.split('\n')) {
    final result = tokenizeLine(grammar, line, state);
    state = result.endState;
    lines.add(result.tokens);
  }
  return lines;
}

const _samples = [
  ('javascript', 'const a = foo(b, "c") + 1; if (a) { b.c(d); } '),
  ('javascript', r'function f() { return `a ${b}`; } class A extends B {} '),
  ('typescript', 'const a: number = foo(b, "c") + 1; if (a) { b.c(d); } '),
  ('tsx', 'const a: number = foo(b, "c") + 1; if (a) { b.c(d); } '),
  ('python', 'x = foo(a, "b") + [1, 2]; '),
  ('css', '.a:hover { color: #fff; margin: 0 auto; } '),
  ('html', '<div class="card"><p id="a">Hello &amp; bye</p></div>'),
  ('html', '<svg viewBox="0 0 1 1"><circle r="1"/></svg>'),
];
