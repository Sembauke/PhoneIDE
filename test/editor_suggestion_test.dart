import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    final text = find.byKey(const ValueKey('phone-ide-suggestion-text'));
    expect(tester.getTopLeft(text).dx, closeTo(caret.dx, 1));
    await tester.tapAt(caret.translate(5, 5));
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

  // What came out of trying to break it.

  final button = find.byIcon(Icons.chevron_right_rounded);
  final text = find.byKey(const ValueKey('phone-ide-suggestion-text'));

  void useScreen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder fieldOf(TextEditingController controller) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.controller == controller);

  RenderEditable editableOf(
          WidgetTester tester, TextEditingController controller) =>
      tester
          .state<EditableTextState>(find.descendant(
              of: fieldOf(controller), matching: find.byType(EditableText)))
          .renderEditable;

  /// Like [type], with a | at the cursor.
  Future<void> typeAt(WidgetTester tester, EditorState state, String code,
      {TextRange composing = TextRange.empty}) async {
    await type(tester, state, state.inController.text);
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: code.replaceFirst('|', ''),
        selection: TextSelection.collapsed(offset: code.indexOf('|')),
        composing: composing));
    await tester.pumpAndSettle();
  }

  testWidgets('it goes when another region gets the focus', (tester) async {
    final state = await open(tester, 'python', 'user_name = 1\n\nprint(1)\n',
        region: EditorRegionOptions(start: 1, end: 3));
    Future<void> focus(TextEditingController controller) async {
      tester.widget<TextField>(fieldOf(controller)).focusNode!.requestFocus();
      await tester.pump(const Duration(seconds: 1));
    }

    await focus(state.inController);
    state.inController.selection = const TextSelection.collapsed(offset: 0);
    await focus(state.afterController);
    await tester.showKeyboard(fieldOf(state.afterController));
    final after = state.afterController.text;
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: '${after}us',
        selection: TextSelection.collapsed(offset: after.length + 2)));
    await tester.pumpAndSettle();
    expect(suggestion, findsOneWidget);
    await focus(state.inController);
    expect(suggestion, findsNothing);
    expect(state.inController.text, '');
    expect(state.afterController.text, '${after}us');
  });

  testWidgets('a double tap leaves the cursor between the tags',
      (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<h2>');
    final place = tester.getCenter(button);
    await tester.tapAt(place);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tapAt(place);
    await tester.pump(const Duration(seconds: 1));
    expect(state.inController.text, '<h2></h2>');
    expect(state.inController.selection.baseOffset, 4);
  });

  testWidgets('a tap on the next line is for that line', (tester) async {
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    const code = 'const userName = 1;\nus|\nconsole.log("a long line here");';
    await typeAt(tester, state, code);
    final line = tester.getRect(suggestion);
    for (final x in [line.left + 10, tester.getCenter(button).dx]) {
      await tester.tapAt(Offset(x, line.bottom + 1));
      await tester.pump(const Duration(seconds: 1));
      expect(state.inController.text, code.replaceFirst('|', ''));
    }
  });

  testWidgets('a long press on it is for the field', (tester) async {
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    await type(tester, state, 'const userName = 1;\nus');
    await tester
        .longPressAt(tester.getTopLeft(suggestion) + const Offset(9, 9));
    await tester.pumpAndSettle();
    expect(state.inController.text, 'const userName = 1;\nus');
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
  });

  testWidgets('it completes a word that is still being composed',
      (tester) async {
    final code = 'user_name = 1\n${'x = 1\n' * 14000}';
    final state = await open(tester, 'python', code);
    await typeAt(tester, state, '${code}us|',
        composing: TextRange(start: code.length, end: code.length + 2));
    // Large documents are formatted in the background.
    for (var i = 0; i < 100 && suggestion.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    tester.widget<GestureDetector>(suggestion).onTap!();
    await tester.pump(const Duration(seconds: 1));
    expect(state.inController.text, endsWith('\nuser_name'));
  });

  testWidgets('it stays while typing on', (tester) async {
    const code = 'const userName = 1;\n';
    final state = await open(tester, 'javascript', code);
    await type(tester, state, '${code}us');
    final end = tester.getTopRight(text).dx;
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: '${code}use',
        selection: TextSelection.collapsed(offset: code.length + 3)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopRight(text).dx, closeTo(end, 1.5));
    }
  });

  testWidgets('the code after the cursor moves over in its own color',
      (tester) async {
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    Map<String, Color?> colorsOf(InlineSpan span) {
      final colors = <String, Color?>{};
      span.visitChildren((span) {
        if (span is TextSpan && span.text != null) {
          colors[span.text!] = span.style?.color;
        }
        return true;
      });
      return colors;
    }

    RenderEditable field() => editableOf(tester, state.inController);
    await typeAt(tester, state, 'const userName = 1;\nalert(us|);');
    final moved = colorsOf(tester.widget<Text>(text).textSpan!);
    expect(moved.keys, ['erName', ');']);
    // Not painted twice, and nothing is painted over the cursor.
    expect(colorsOf(field().text!)[');'], Colors.transparent);

    state.inController.selection = const TextSelection.collapsed(offset: 3);
    await tester.pumpAndSettle();
    expect(colorsOf(field().text!)[');'], moved[');']);
  });

  testWidgets('the view goes back when the code gets shorter', (tester) async {
    useScreen(tester, const Size(360, 640));
    final state =
        await open(tester, 'javascript', 'const a = 1; // ${'word ' * 30}');
    final scroll = state.horizontalController;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(500));
    state.inController.text = 'let b = 2;';
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
  });

  for (final (name, language, code, typed) in [
    (
      'a long word',
      'javascript',
      'const averageTemperatureValue = 1;\n',
      'f(1234567, avera'
    ),
    (
      'a word longer than the screen',
      'javascript',
      'const ${'average' * 9} = 1;\n',
      'average'
    ),
    (
      'tabs',
      'python',
      'average_temperature = 1\nif 1:\n\tif 1:\n\t\tif 1:\n',
      '\t\t\taverag'
    ),
  ]) {
    testWidgets('the button is on the screen: $name', (tester) async {
      useScreen(tester, const Size(320, 640));
      final state = await open(tester, language, code);
      await type(tester, state, '$code$typed');
      expect(tester.getTopRight(button).dx, lessThanOrEqualTo(320));
      expect(tester.getTopLeft(suggestion).dx, greaterThan(0));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(state.inController.text.length, greaterThan('$code$typed'.length));
      final field = editableOf(tester, state.inController);
      final caret = field.localToGlobal(field
          .getLocalRectForCaret(state.inController.selection.extent)
          .topLeft);
      expect(caret.dx, lessThanOrEqualTo(320));
    });
  }

  testWidgets('a screen reader hears the word, after the code', (tester) async {
    final semantics = tester.ensureSemantics();
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    await type(tester, state, 'const userName = 1;\nus');
    final node = tester.getSemantics(
        find.byKey(const ValueKey('phone-ide-suggestion-button')));
    expect(
        node,
        isSemantics(
            label: 'Complete userName',
            isButton: true,
            hasTapAction: true,
            isLiveRegion: true));
    final order = <SemanticsNode>[];
    void visit(SemanticsNode node) {
      order.add(node);
      node
          .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
          .forEach(visit);
    }

    visit(node.owner!.rootSemanticsNode!);
    final field = order.indexWhere(
        (node) => node.getSemanticsData().flagsCollection.isTextField);
    expect(field, inExclusiveRange(-1, order.indexOf(node)));
    semantics.dispose();
  });

  testWidgets('it is the same in a right-to-left app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Editor(
            options: EditorOptions(showSuggestions: true),
            defaultLanguage: 'javascript',
            defaultValue: 'const userName = 1;\n',
            path: 'rtl.js',
          ),
        ),
      ),
    ));
    await settleEditor(tester);
    final state = tester.state<EditorState>(find.byType(Editor));
    await type(tester, state, 'const userName = 1;\nus');
    final field = editableOf(tester, state.inController);
    final caret = field.localToGlobal(
        field.getLocalRectForCaret(const TextPosition(offset: 22)).topLeft);
    expect(tester.getTopLeft(text).dx, closeTo(caret.dx, 1));
    expect(
        tester.getTopLeft(button).dx, greaterThan(tester.getTopRight(text).dx));
  });

  testWidgets('the view stays while typing fast in brackets', (tester) async {
    useScreen(tester, const Size(360, 640));
    const code = 'average = 1\nprint(12345678, 12345678, 12345678';
    final state = await open(tester, 'python', 'average = 1\n');
    await type(tester, state, '$code, a');
    final offset = state.horizontalController.offset;
    expect(offset, greaterThan(0));
    for (final typed in ['av', 'ave', 'aver', 'avera']) {
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: '$code, $typed',
          selection:
              TextSelection.collapsed(offset: code.length + 2 + typed.length)));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(state.horizontalController.offset,
            greaterThanOrEqualTo(offset - 1));
      }
    }
    await tester.pumpAndSettle();
  });

  testWidgets('it scrolls at once with reduced motion', (tester) async {
    useScreen(tester, const Size(360, 640));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    const code = 'const averageTemp = 1;\n';
    final state = await open(tester, 'javascript', code);
    await type(tester, state, '${code}foo(bar, 12345, 678, a');
    const next = '${code}foo(bar, 12345, 678, av';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: next, selection: TextSelection.collapsed(offset: next.length)));
    final offsets = <double>{};
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      offsets.add(state.horizontalController.offset);
    }
    expect(offsets.length, lessThanOrEqualTo(2));
  });

  testWidgets('it goes when the language changes', (tester) async {
    final state = await open(tester, 'javascript', 'const userName = 1;\n');
    await type(tester, state, 'const userName = 1;\nus');
    expect(suggestion, findsOneWidget);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Editor(
          options: EditorOptions(showSuggestions: true),
          defaultLanguage: 'python',
          defaultValue: 'const userName = 1;\n',
          path: 'suggestion.javascript',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
  });
}
