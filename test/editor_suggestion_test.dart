import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'editor_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => TextMateHighlighterRegistry.instance.initialize());
  final suggestion = find.byKey(const ValueKey('phone-ide-suggestion'));

  Future<EditorState> open(WidgetTester tester, String language, String code,
      {bool show = true, EditorRegionOptions? region}) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Editor(
          options: EditorOptions(showSuggestions: show, regionOptions: region),
          defaultLanguage: language,
          defaultValue: code,
          path: 'suggestion.$language',
        ),
      ),
    ));
    await settleEditor(tester);
    return tester.state<EditorState>(find.byType(Editor));
  }

  Future<void> type(WidgetTester tester, EditorState state, String text) async {
    final field = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.controller == state.inController);
    await tester.showKeyboard(field);
    await tester.pump(const Duration(seconds: 1));
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length)));
    await tester.pumpAndSettle();
  }

  for (final (language, code, typed, expected) in [
    ('javascript', 'const userName = 1;\n', 'us', 'erName'),
    ('python', 'user_name = 1\n', 'us', 'er_name'),
    ('css', 'h1 {\n', '  back', 'ground-color: '),
    ('html', '<p>One</p>\n', '<bu', 'tton'),
  ]) {
    testWidgets('a tap completes the word in $language', (tester) async {
      final state = await open(tester, language, code);
      final saved = <String>[];
      final editor = tester.widget<Editor>(find.byType(Editor));
      editor.onTextChange.stream.listen(saved.add);
      expect(suggestion, findsNothing);

      await type(tester, state, '$code$typed');
      expect(suggestion, findsOneWidget);
      expect(state.inController.text, '$code$typed');

      // Flutter's native history groups edits within half a second.
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(tester.getTopLeft(suggestion) + const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(state.inController.text, '$code$typed$expected');
      expect(state.inController.selection,
          TextSelection.collapsed(offset: '$code$typed$expected'.length));
      expect(saved.last, '$code$typed$expected');
      expect(suggestion, findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isTrue);

      await tester.pump(const Duration(seconds: 1));
      state.undo();
      await tester.pumpAndSettle();
      expect(state.inController.text, '$code$typed');
    });
  }

  test('the options for suggestions are kept', () {
    final options = EditorOptions(
        showSuggestions: true, suggestionColor: const Color(0xFF00FF00));
    expect(options.copyWith(fontSize: 20).showSuggestions, isTrue);
    expect(options.copyWith(fontSize: 20).suggestionColor,
        const Color(0xFF00FF00));
    expect(options.copyWith(suggestionColor: null).suggestionColor, isNull);
    expect(options, isNot(options.copyWith(showSuggestions: false)));
  });

  testWidgets('it starts where the cursor is', (tester) async {
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    await type(tester, state, 'const userName = 1;\nus');
    final editable = tester
        .state<EditableTextState>(find.byType(EditableText))
        .renderEditable;
    final caret = editable.localToGlobal(
        editable.getLocalRectForCaret(const TextPosition(offset: 22)).topLeft);
    final text =
        find.descendant(of: suggestion, matching: find.byType(RichText)).first;
    expect(tester.getTopLeft(text).dx, closeTo(caret.dx, 1));
    // A tap that is just off still counts.
    await tester.tapAt(caret.translate(-5, -5));
    await tester.pumpAndSettle();
    expect(state.inController.text, endsWith('userName'));
  });

  testWidgets('it goes when the cursor moves or the word is ignored',
      (tester) async {
    const code = 'const userName = 1;\n';
    final state = await open(tester, 'javascript', code);
    await type(tester, state, '${code}us');
    expect(suggestion, findsOneWidget);
    state.inController.selection = const TextSelection.collapsed(offset: 3);
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);

    await type(tester, state, '${code}us');
    await type(tester, state, '${code}use');
    expect(suggestion, findsOneWidget);
    await type(tester, state, '${code}usex');
    expect(suggestion, findsNothing);
  });

  testWidgets('the button completes the word, also with code after it',
      (tester) async {
    final state = await open(tester, 'python', 'user_name = 1\n');
    // The editor adds the closing bracket itself.
    await type(tester, state, 'user_name = 1\nprint');
    await type(tester, state, 'user_name = 1\nprint(');
    final text = state.inController.text;
    expect(text, 'user_name = 1\nprint()');
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text.replaceFirst('()', '(us)'),
        selection: TextSelection.collapsed(offset: text.length + 1)));
    await tester.pumpAndSettle();
    final button = find.byIcon(Icons.chevron_right_rounded);
    // A thumb often lands a bit to the right of it.
    await tester.tapAt(tester.getCenter(button).translate(30, 6));
    await tester.pumpAndSettle();
    expect(state.inController.text, 'user_name = 1\nprint(user_name)');
    expect(button, findsNothing);
  });

  testWidgets('the cursor goes between tags', (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<h2>');
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(state.inController.text, '<h2></h2>');
    expect(state.inController.selection.baseOffset, 4);
  });

  testWidgets('names from outside of the editable region count',
      (tester) async {
    final state = await open(
        tester, 'javascript', 'const userName = 1;\n\nalert(1);',
        region: EditorRegionOptions(start: 1, end: 3));
    await type(tester, state, 'us');
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(state.inController.text, 'userName');
    expect(state.beforeController.text, 'const userName = 1;');
  });

  testWidgets('there are none for changes that were not typed', (tester) async {
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    const code = 'const userName = 1;\nus';
    state.inController.value = const TextEditingValue(
        text: code, selection: TextSelection.collapsed(offset: code.length));
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
  });

  testWidgets('there are none unless they are turned on', (tester) async {
    const code = 'const userName = 1;\n';
    final state = await open(tester, 'javascript', code, show: false);
    await type(tester, state, '${code}us');
    expect(suggestion, findsNothing);
  });

  testWidgets('one that does not fit on the screen is scrolled to',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const code = 'const averageTemperature = 1;\n      if (averageTempe';
    final state =
        await open(tester, 'javascript', 'const averageTemperature = 1;\n');
    await type(tester, state, code);
    await tester.pumpAndSettle();
    expect(tester.getTopRight(find.byIcon(Icons.chevron_right_rounded)).dx,
        lessThan(360));
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(state.inController.text, endsWith('if (averageTemperature'));
  });
}
