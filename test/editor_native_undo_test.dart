import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'editor_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => TextMateHighlighterRegistry.instance.initialize());

  for (final language in ['javascript', 'html', 'css', 'python']) {
    testWidgets('undo and redo work in $language', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Editor(
            options: EditorOptions(),
            defaultLanguage: language,
            defaultValue: 'a',
            path: 'undo.$language',
          ),
        ),
      ));
      await settleEditor(tester);
      final state = tester.state<EditorState>(find.byType(Editor));

      await tester.showKeyboard(find.byType(TextField));
      // Flutter's native history groups edits within half a second.
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byType(TextField), 'ab');
      await tester.pump(const Duration(seconds: 1));

      state.undo();
      await tester.pump();
      expect(state.inController.text, 'a');

      state.redo();
      await tester.pump();
      expect(state.inController.text, 'ab');
    });
  }
}
