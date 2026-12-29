import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/language_registry.dart';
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
}
