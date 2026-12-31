import 'dart:ui';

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
    ('html', '<p>One</p>\n', '<ifr', 'ame'),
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
  final rest = find.byKey(const ValueKey('phone-ide-suggestion-rest'));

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
    await tester.tap(suggestion);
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
    expect(tester.widget<Text>(text).textSpan!.toPlainText(), 'erName');
    final moved = colorsOf(tester.widget<Text>(rest).textSpan!);
    expect(moved.keys, [');']);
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

  // What came out of trying to break it again.

  const js = 'const userName = 1;\n';

  Widget app(String language, String code, EditorOptions options,
          {bool bold = false, TextDirection direction = TextDirection.ltr}) =>
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(boldText: bold),
            child: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: Editor(
                    options: options,
                    defaultLanguage: language,
                    defaultValue: code,
                    path: 'again.$language'),
              ),
            ),
          ),
        ),
      );

  Future<EditorState> start(WidgetTester tester, Widget app) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(app);
    await settleEditor(tester);
    return tester.state<EditorState>(find.byType(Editor));
  }

  /// The code that the field itself doesn't paint.
  String hiddenIn(WidgetTester tester, TextEditingController controller) {
    final hidden = StringBuffer();
    editableOf(tester, controller).text!.visitChildren((span) {
      if (span is TextSpan && span.style?.color == Colors.transparent) {
        hidden.write(span.text ?? '');
      }
      return true;
    });
    return '$hidden';
  }

  testWidgets('all code is there when the editor becomes read-only',
      (tester) async {
    final options = EditorOptions(showSuggestions: true);
    final state = await start(tester, app('javascript', js, options));
    await typeAt(tester, state, '${js}alert(us|);');
    expect(hiddenIn(tester, state.inController), ');');
    await tester
        .pumpWidget(app('javascript', js, options.copyWith(isEditable: false)));
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
    expect(hiddenIn(tester, state.inController), '');
  });

  testWidgets('all code is there when the cursor of another region moves',
      (tester) async {
    final state = await open(tester, 'javascript', '$js\nalert(1);',
        region: EditorRegionOptions(start: 1, end: 3));
    await typeAt(tester, state, 'alert(us|);');
    expect(hiddenIn(tester, state.inController), ');');
    state.afterController.selection = const TextSelection.collapsed(offset: 2);
    await tester.pumpAndSettle();
    expect(hiddenIn(tester, state.inController), '');
  });

  testWidgets('an app that listens to the code can turn it off',
      (tester) async {
    Widget listening(bool show, [EditorState? state]) => Column(
          textDirection: TextDirection.ltr,
          children: [
            if (state != null)
              ListenableBuilder(
                  listenable: state.inController,
                  builder: (_, __) => const SizedBox()),
            Expanded(
                key: const ValueKey('app'),
                child: app(
                    'javascript', js, EditorOptions(showSuggestions: show))),
          ],
        );
    final state = await start(tester, listening(true));
    await tester.pumpWidget(listening(true, state));
    await typeAt(tester, state, '${js}alert(us|);');
    expect(suggestion, findsOneWidget);
    await tester.pumpWidget(listening(false, state));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(suggestion, findsNothing);
    expect(hiddenIn(tester, state.inController), '');
  });

  testWidgets('bold text fits', (tester) async {
    useScreen(tester, const Size(360, 640));
    const line = 'print(mmmmmm, wwwwwwww, mmmmmmm, "words in a string")';
    final state = await start(
        tester,
        app('python', 'user_name = 1\n$line',
            EditorOptions(showSuggestions: true),
            bold: true));
    // Each line stays on one row.
    final editable = editableOf(tester, state.inController);
    expect(editable.size.height, closeTo(editable.preferredLineHeight * 2, 1));
    await typeAt(tester, state, 'user_name = 1\nprint(us|)');
    for (final part in [text, rest]) {
      final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: part, matching: find.byType(RichText)));
      expect(paragraph.didExceedMaxLines, isFalse);
    }
  });

  testWidgets('the view slides back', (tester) async {
    useScreen(tester, const Size(640, 360));
    const code = 'const averageTemperature = 1;\n';
    final state = await open(tester, 'javascript', code);
    await typeAt(tester, state, '${code}foo(1, 2, 3, av|);');
    final first = state.horizontalController.offset;
    expect(first, greaterThan(20));
    final next = '${code}foo(1, 2, 3, avg';
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: '$next);',
        selection: TextSelection.collapsed(offset: next.length)));
    final offsets = <double>[];
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      offsets.add(state.horizontalController.offset);
    }
    expect(offsets.first, first);
    expect(offsets.where((offset) => offset > 0 && offset < first), isNotEmpty);
    expect(offsets.last, 0);
    expect(state.horizontalController.position.maxScrollExtent, 0);
  });

  testWidgets('a word that does not fit leaves the code after it',
      (tester) async {
    useScreen(tester, const Size(280, 568));
    const code = 'const averageTemperature = 1;\n';
    final state = await open(tester, 'javascript', code);
    await typeAt(tester, state, '${code}foo(av|);');
    RenderParagraph paragraph(Finder part) => tester.renderObject(
        find.descendant(of: part, matching: find.byType(RichText)));
    expect(paragraph(text).didExceedMaxLines, isTrue);
    expect(paragraph(rest).didExceedMaxLines, isFalse);
    expect(tester.getTopRight(button).dx, lessThan(280));
  });

  testWidgets('the cursor stays in view in a right-to-left app',
      (tester) async {
    useScreen(tester, const Size(360, 640));
    final code = 'user_name = 1\n# ${'word ' * 40}\n';
    final state = await start(
        tester,
        app('python', code, EditorOptions(showSuggestions: true),
            direction: TextDirection.rtl));
    await typeAt(tester, state, '${code}us|');
    await tester.tap(button);
    await tester.pumpAndSettle();
    final editable = editableOf(tester, state.inController);
    final caret = editable.localToGlobal(editable
        .getLocalRectForCaret(state.inController.selection.extent)
        .topLeft);
    expect(caret.dx, inInclusiveRange(0, 360));
  });

  testWidgets('a slow click completes the word', (tester) async {
    final state = await open(tester, 'javascript', js);
    await typeAt(tester, state, '${js}us|');
    final click = await tester.startGesture(tester.getCenter(button),
        kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 300));
    await click.up();
    await tester.pumpAndSettle();
    expect(state.inController.text, endsWith('userName'));
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('a tap on the code after it is not for the suggestion',
      (tester) async {
    final state = await open(tester, 'javascript', js);
    await typeAt(tester, state, '${js}alert(us|);');
    await tester.tap(rest, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(state.inController.text, '${js}alert(us);');
    expect(suggestion, findsNothing);
  });

  for (final (width, name) in [
    (390.0, 'userName'),
    (320.0, 'averageTemperatureOfTheRoom'),
  ]) {
    testWidgets('a tap on shifted code uses its displayed position at $width',
        (tester) async {
      useScreen(tester, Size(width, 844));
      final prefix = 'const $name = "Ada";\n';
      final before = '${prefix}console.log(${name.substring(0, 2)}';
      final state = await open(tester, 'javascript', prefix);
      for (final index in [0, 1, 2]) {
        await type(tester, state, prefix);
        await typeAt(tester, state, '$before|);');
        final moved = tester.getRect(rest);
        await tester.tapAt(Offset(
            moved.left + moved.width * index / 2 + (index == 2 ? -1 : 1),
            moved.center.dy));
        await tester.pumpAndSettle();
        expect(state.inController.text, '$before);');
        expect(state.inController.selection.isCollapsed, isTrue);
        expect(
            state.inController.selection.extentOffset, before.length + index);
        expect(suggestion, findsNothing);
      }
    }, variant: TargetPlatformVariant.mobile());
  }

  testWidgets('a long press on shifted code still reaches the field',
      (tester) async {
    final state = await open(tester, 'javascript', js);
    await typeAt(tester, state, '${js}alert(us|);');
    await tester.longPressAt(tester.getCenter(rest));
    await tester.pumpAndSettle();
    expect(state.inController.text, '${js}alert(us);');
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    expect(suggestion, findsNothing);
  });

  testWidgets('a long press can drag a selection from shifted code',
      (tester) async {
    final state = await open(tester, 'javascript', js);
    await typeAt(tester, state, '${js}alert(us|);');
    final field = editableOf(tester, state.inController);
    final destination = field.localToGlobal(field
        .getLocalRectForCaret(const TextPosition(offset: js.length))
        .center);
    final drag = await tester.startGesture(tester.getCenter(rest));
    await tester.pump(const Duration(milliseconds: 600));
    await drag.moveTo(destination);
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await tester.pumpAndSettle();
    expect(state.inController.text, '${js}alert(us);');
    expect(state.inController.selection.isCollapsed, isFalse);
    expect(state.inController.selection.start, js.length);
    expect(suggestion, findsNothing);
  });

  testWidgets('a touch drag from shifted code still scrolls', (tester) async {
    useScreen(tester, const Size(390, 844));
    final prefix = '$js${'let a = 1;\n' * 8}';
    final code = '${prefix}alert(us|);\n${'let b = 2;\n' * 100}';
    final state = await open(tester, 'javascript', prefix);
    await typeAt(tester, state, code);
    final before = state.scrollController.offset;
    await tester.dragFrom(tester.getCenter(rest), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(state.inController.text, code.replaceFirst('|', ''));
    expect(state.scrollController.offset, greaterThan(before));
  });

  testWidgets('dragging from shifted code still selects text', (tester) async {
    final state = await open(tester, 'javascript', js);
    await typeAt(tester, state, '${js}alert(us|);');
    final field = editableOf(tester, state.inController);
    final destination = field.localToGlobal(field
        .getLocalRectForCaret(const TextPosition(offset: js.length))
        .center);
    final drag = await tester.startGesture(tester.getCenter(rest),
        kind: PointerDeviceKind.mouse);
    await drag.moveTo(destination);
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await tester.pumpAndSettle();
    expect(state.inController.text, '${js}alert(us);');
    expect(state.inController.selection.isCollapsed, isFalse);
    expect(state.inController.selection.start, js.length);
    expect(suggestion, findsNothing);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('it stays when a large document has been formatted',
      (tester) async {
    final code = 'user_name = 1\n${'x = 1\n' * 14000}';
    final state = await open(tester, 'python', code);
    await tester.showKeyboard(fieldOf(state.inController));
    await tester.pump(const Duration(seconds: 1));
    for (final typed in ['print', 'print(', 'print(us']) {
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: '$code$typed',
          selection: TextSelection.collapsed(offset: '$code$typed'.length)));
      await tester.pump(const Duration(milliseconds: 1));
    }
    for (var i = 0;
        i < 40 && !state.inController.text.endsWith('print(us)');
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();
    expect(state.inController.text, endsWith('print(us)'));
    expect(suggestion, findsOneWidget);
  });

  testWidgets('turning it on or off keeps the keyboard and the history',
      (tester) async {
    Widget shown(bool show) =>
        app('javascript', js, EditorOptions(showSuggestions: show));
    final state = await start(tester, shown(false));
    for (final typed in ['b|', 'bc|']) {
      await typeAt(tester, state, '$js$typed');
      await tester.pump(const Duration(seconds: 1));
    }
    for (final show in [true, false]) {
      final field = tester.state(find.byType(EditableText));
      await tester.pumpWidget(shown(show));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(EditableText)), same(field));
      expect(tester.testTextInput.hasAnyClients, isTrue);
    }
    state.undo();
    await tester.pumpAndSettle();
    expect(state.inController.text, isNot(endsWith('bc')));
  });

  testWidgets('a touch does not leave the button out of view', (tester) async {
    useScreen(tester, const Size(487, 700));
    final state = await open(tester, 'html', '');
    const line = 'cats and dogs and more <bu';
    await typeAt(tester, state, '${line.substring(0, line.length - 1)}|');
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: line, selection: TextSelection.collapsed(offset: line.length)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.tapAt(const Offset(200, 14));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(button).dx, lessThan(487));
  });

  for (final (language, typed, word) in [
    ('javascript', 'console.l', 'console.log'),
    ('python', 'pri', 'print'),
  ]) {
    testWidgets('the brackets of a function are added in $language',
        (tester) async {
      final state = await open(tester, language, '');
      await type(tester, state, typed);
      await tester.pump(const Duration(seconds: 1));
      final saved = <String>[];
      tester
          .widget<Editor>(find.byType(Editor))
          .onTextChange
          .stream
          .listen(saved.add);
      final controller = state.inController;
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(saved, ['$word()']);
      await tester.pump(const Duration(seconds: 1));
      state.undo();
      await tester.pumpAndSettle();
      expect(controller.text, typed);
      state.redo();
      await tester.pumpAndSettle();
      expect(controller.text, '$word()');
      expect(controller.selection.extentOffset, word.length + 1);
    });

    testWidgets('the added bracket can be typed over in $language',
        (tester) async {
      final state = await open(tester, language, '');
      await type(tester, state, typed);
      await tester.pump(const Duration(seconds: 1));
      final controller = state.inController;
      await tester.tap(button);
      await tester.pumpAndSettle();

      Future<void> send(String text, int offset) async {
        tester.testTextInput.updateEditingValue(TextEditingValue(
            text: text, selection: TextSelection.collapsed(offset: offset)));
        await tester.pumpAndSettle();
      }

      await send('$word(1)', word.length + 2);
      await send('$word(1))', word.length + 3);
      expect(controller.text, '$word(1)');
      expect(controller.selection.extentOffset, word.length + 3);
    });
  }

  for (final (code, wanted) in [
    ('log(add(1|)', 'log(add(1)|)'),
    ('log(add(1|))', 'log(add(1)|)'),
    // Over several lines.
    ('foo(bar(() => {\n  a();\n}|);', 'foo(bar(() => {\n  a();\n})|);'),
    ('foo(bar(() => {\n  a();\n}|));', 'foo(bar(() => {\n  a();\n})|);'),
    // The bracket in the comment is not one of the code.
    ('foo(bar(a|) // :)', 'foo(bar(a)|) // :)'),
    // Neither is one that is missing in other code.
    ('foo(\nlog(1|)', 'foo(\nlog(1)|'),
  ]) {
    testWidgets('typing a closing bracket: $code', (tester) async {
      final text = code.replaceFirst('|', '');
      final caret = code.indexOf('|');
      final state = await open(tester, 'javascript', text);
      await typeAt(tester, state, code);
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text.replaceRange(caret, caret, ')'),
          selection: TextSelection.collapsed(offset: caret + 1)));
      await tester.pumpAndSettle();
      final TextEditingValue(text: result, :selection) =
          state.inController.value;
      expect(
          result.replaceRange(
              selection.extentOffset, selection.extentOffset, '|'),
          wanted);
    });
  }

  testWidgets('removing a bracket removes an empty pair', (tester) async {
    final state = await open(tester, 'javascript', 'log()');
    await typeAt(tester, state, 'log(|)');
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'log)', selection: TextSelection.collapsed(offset: 3)));
    await tester.pumpAndSettle();
    expect(state.inController.text, 'log');
  });
  Future<void> edit(WidgetTester tester, EditorState state, String inserted,
      {bool backspace = false, TextRange composing = TextRange.empty}) async {
    final value = state.inController.value;
    final start = value.selection.start - (backspace ? 1 : 0);
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: value.text.replaceRange(start, value.selection.end, inserted),
        selection: TextSelection.collapsed(offset: start + inserted.length),
        composing: composing));
    await tester.pumpAndSettle();
  }

  for (final (language, code) in [
    ('html', '<p>Hello (|)</p>'),
    ('html', '<a title="hello (|)">'),
    ('javascript', 'const s = "hello (|)";'),
    ('javascript', "const s = 'hello (|)';"),
    ('javascript', '// hello (|)'),
    ('javascript', '/* hello\n (|) */'),
    ('javascript', 'const s = `hello (|)`;'),
    ('javascript', r'const s = `hello ${"(|)"}`;'),
    ('javascript', r'const s = /[(|)]/;'),
    ('css', 'p { content: "hello (|)"; }'),
    ('css', '/* hello\n (|) */'),
    ('html', '<script>const s = `hello (|)`;</script>'),
  ]) {
    for (final backspace in [true, false]) {
      testWidgets('literal parentheses in $language: $code, $backspace',
          (tester) async {
        final original = code.replaceFirst('|', '');
        final state = await open(tester, language, original);
        await typeAt(tester, state, code);
        final caret = code.indexOf('|');
        await edit(tester, state, backspace ? '' : ')', backspace: backspace);
        expect(
            state.inController.text,
            original.replaceRange(
                caret - (backspace ? 1 : 0), caret, backspace ? '' : ')'));
        expect(state.inController.selection.extentOffset,
            caret + (backspace ? -1 : 1));
      });
    }
  }

  for (final (language, code) in [
    ('javascript', r'const s = `hello ${log(|)}`;'),
    ('javascript', r'const s = `hello ${`nested ${log(|)}`}`;'),
    ('css', 'p { width: calc(|); }'),
    ('html', '<script>log(|)</script>'),
    ('html', '<style>p { width: calc(|); }</style>'),
  ]) {
    for (final backspace in [true, false]) {
      testWidgets('code parentheses in $language: $code, $backspace',
          (tester) async {
        final original = code.replaceFirst('|', '');
        final state = await open(tester, language, original);
        await typeAt(tester, state, code);
        final caret = code.indexOf('|');
        await edit(tester, state, backspace ? '' : ')', backspace: backspace);
        expect(
            state.inController.text,
            backspace
                ? original.replaceRange(caret - 1, caret + 1, '')
                : original);
        expect(state.inController.selection.extentOffset,
            caret + (backspace ? -1 : 1));
      });
    }
  }

  testWidgets('the closing quote of a completed attribute can be typed',
      (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<div cla');
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(state.inController.text, '<div class=""');
    expect(state.inController.selection.extentOffset, 12);
    for (final character in 'card"'.split('')) {
      await edit(tester, state, character);
    }
    expect(state.inController.text, '<div class="card"');
    expect(state.inController.selection.extentOffset, 17);
  });

  testWidgets('Backspace removes both quotes of an empty attribute',
      (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<a hr');
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(state.inController.text, '<a href=""');
    await edit(tester, state, '', backspace: true);
    expect(state.inController.text, '<a href=');
    expect(state.inController.selection.extentOffset, 8);
  });

  for (final backspace in [true, false]) {
    testWidgets('quotes in the text of an element are text: $backspace',
        (tester) async {
      final state = await open(tester, 'html', '');
      await typeAt(tester, state, '<p>Hello "|"</p>');
      await edit(tester, state, backspace ? '' : '"', backspace: backspace);
      expect(state.inController.text,
          backspace ? '<p>Hello "</p>' : '<p>Hello """</p>');
    });
  }

  testWidgets('generated HTML quotes follow edits and multiple attributes',
      (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<a hr');
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    state.inController.selection =
        TextSelection.collapsed(offset: state.inController.text.length);
    await edit(tester, state, ' cla');
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(state.inController.text, '<a href="" class=""');
    state.inController.selection = const TextSelection.collapsed(offset: 0);
    await edit(tester, state, '<p>before</p>\n');
    state.inController.selection =
        TextSelection.collapsed(offset: state.inController.text.length - 1);
    await edit(tester, state, '', backspace: true);
    expect(state.inController.text, '<p>before</p>\n<a href="" class=');
    state.inController.selection = TextSelection.collapsed(
        offset: state.inController.text.indexOf('""') + 1);
    await edit(tester, state, '', backspace: true);
    expect(state.inController.text, '<p>before</p>\n<a href= class=');
  });

  testWidgets('Backspace in a nonempty HTML value keeps the closing quote',
      (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<a hr');
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    await edit(tester, state, 'x');
    await edit(tester, state, '', backspace: true);
    expect(state.inController.text, '<a href=""');
    expect(state.inController.selection.extentOffset, 9);
  });

  testWidgets('composing text does not overtype an HTML completion quote',
      (tester) async {
    final state = await open(tester, 'html', '');
    await type(tester, state, '<a hr');
    await tester.tapAt(tester.getCenter(button));
    await tester.pumpAndSettle();
    await edit(tester, state, '"',
        composing: const TextRange(start: 9, end: 10));
    expect(state.inController.text, '<a href="""');
    expect(state.inController.selection.extentOffset, 10);
  });

  for (final backspace in [true, false]) {
    testWidgets('generated quotes become literal in HTML prose: $backspace',
        (tester) async {
      final state = await open(tester, 'html', '');
      await type(tester, state, '<a hr');
      await tester.tapAt(tester.getCenter(button));
      await tester.pumpAndSettle();
      state.inController.selection =
          const TextSelection(baseOffset: 0, extentOffset: 8);
      await edit(tester, state, '<p>text ');
      state.inController.selection = const TextSelection.collapsed(offset: 9);
      await edit(tester, state, backspace ? '' : '"', backspace: backspace);
      expect(state.inController.text, backspace ? '<p>text "' : '<p>text """');
    });
  }

  const pause = Duration(milliseconds: 500);

  String shown(EditorState state) {
    final TextEditingValue(:text, :selection) = state.inController.value;
    return text.replaceRange(
        selection.extentOffset, selection.extentOffset, '|');
  }

  for (final (language, states) in [
    (
      'javascript',
      ['console.log("Hi|");', 'console.log("Hi"|);', 'console.log("Hi");|']
    ),
    ('python', ['print("Hi|")', 'print("Hi"|)', 'print("Hi")|']),
    ('html', ['<ul>\n  <li>One|</li>\n</ul>', '<ul>\n  <li>One</li>|\n</ul>']),
    ('css', ['h1 {\n  color: red;|\n}', 'h1 {\n  color: red;\n}|']),
  ]) {
    testWidgets('taps go past what is closed in $language', (tester) async {
      final state = await open(tester, language, 'a');
      final saved = <String>[];
      await typeAt(tester, state, states.first);
      tester
          .widget<Editor>(find.byType(Editor))
          .onTextChange
          .stream
          .listen(saved.add);
      // Not while someone is typing.
      expect(button, findsNothing);
      await tester.pump(pause);
      for (final next in states.skip(1)) {
        // It adds no code, so there is none to show.
        expect(suggestion, findsNothing);
        await tester.tap(button);
        await tester.pump();
        expect(shown(state), next);
      }
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
    });
  }

  testWidgets('the button comes when typing stops', (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'log("H|")');
    for (final text in ['Hi', 'Hi ', 'Hi t']) {
      await tester.pump(pause ~/ 2);
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: 'log("$text")',
          selection: TextSelection.collapsed(offset: 5 + text.length)));
      await tester.pump();
      expect(button, findsNothing);
    }
    await tester.pump(pause);
    expect(button, findsOneWidget);
    // Moving the cursor is not typing.
    state.inController.selection = const TextSelection.collapsed(offset: 6);
    await tester.pump(pause);
    expect(button, findsNothing);
  });

  testWidgets('a word goes before the bracket after it', (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'const userName = 1;\nlog(us|)');
    await tester.pump(pause);
    await tester.tap(button);
    await tester.pump();
    expect(shown(state), 'const userName = 1;\nlog(userName|)');
    // The second tap of a double tap does nothing.
    expect(button, findsNothing);
    await tester.pump(pause);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(shown(state), 'const userName = 1;\nlog(userName)|');
  });

  testWidgets('it stays in the part that can be edited', (tester) async {
    final state = await open(tester, 'javascript', 'a(() => {\nb\n});',
        region: EditorRegionOptions(start: 1, end: 3));
    await typeAt(tester, state, 'b();|');
    await tester.pump(pause);
    expect(button, findsNothing);
  });

  testWidgets('a word that is being composed is kept', (tester) async {
    final state = await open(tester, 'python', 'a');
    await typeAt(tester, state, 'print("Hi|")',
        composing: const TextRange(start: 7, end: 9));
    await tester.pump(pause);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(shown(state), 'print("Hi"|)');
    expect(state.inController.value.composing, TextRange.empty);
  });

  testWidgets('undo is not about where the cursor went', (tester) async {
    final state = await open(tester, 'python', 'a');
    await typeAt(tester, state, 'print("Hi|")');
    await tester.pump(pause);
    await tester.tap(button);
    await tester.pumpAndSettle();
    state.undo();
    await tester.pumpAndSettle();
    expect(state.inController.text, 'a');
  });

  testWidgets('a screen reader says what is passed', (tester) async {
    final semantics = tester.ensureSemantics();
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'log(1|);');
    await tester.pump(pause);
    expect(find.bySemanticsLabel('Go past );'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('it comes into view after a long line', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state,
        'const button = document.getElementById("submit-button|");');
    await tester.pump(pause);
    await tester.pumpAndSettle();
    expect(tester.getRect(button).right, lessThan(320));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(shown(state),
        'const button = document.getElementById("submit-button"|);');
    expect(tester.getRect(button).right, lessThan(320));
  });

  testWidgets('it stays in view when the closing code is wider',
      (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = await open(tester, 'html', 'a');
    final closing = List.filled(8, '</section>').join();
    final opening = List.filled(8, '<section>').join();
    await typeAt(tester, state, '${opening}Hello|$closing');
    await tester.pump(pause);
    await tester.pumpAndSettle();
    expect(tester.getRect(button).left, greaterThan(0));
    expect(tester.getRect(button).right, lessThan(320));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(shown(state),
        '${opening}Hello</section>|${closing.replaceFirst('</section>', '')}');
  });

  testWidgets('it scrolls to a row below the view', (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state,
        'if (a) {\n  if (b) {\n${'    c();\n' * 60}    d();|\n  }\n}\n${'e();\n' * 9}');
    await tester.pump(pause);
    await tester.pumpAndSettle();
    final height =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    for (var i = 0; i < 2; i++) {
      await tester.tap(button);
      await tester.pumpAndSettle();
      final render = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      final caret = render
          .getLocalRectForCaret(state.inController.selection.extent)
          .shift(render.localToGlobal(Offset.zero));
      expect(caret.bottom, lessThanOrEqualTo(height + .1));
    }
    expect(shown(state), contains('\n}|\n'));
  });

  testWidgets('it also comes when the keyboard finishes a word',
      (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'log("Hi|");',
        composing: const TextRange(start: 5, end: 7));
    await tester.pump(const Duration(milliseconds: 100));
    tester.testTextInput.updateEditingValue(
        state.inController.value.copyWith(composing: TextRange.empty));
    await tester.pump(pause);
    expect(button, findsOneWidget);
  });

  testWidgets('no button without suggestions', (tester) async {
    final state = await open(tester, 'javascript', 'a', show: false);
    await typeAt(tester, state, 'log(1|);');
    await tester.pump(pause);
    expect(button, findsNothing);
  });

  Future<void> press(WidgetTester tester, EditorState state, String key,
      {TextRange composing = TextRange.empty}) async {
    final TextEditingValue(:text, :selection) = state.inController.value;
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text.replaceRange(selection.start, selection.end, key),
        selection:
            TextSelection.collapsed(offset: selection.start + key.length),
        composing: composing));
    await tester.pump();
  }

  testWidgets('brackets and quotes close while typing', (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, '|');
    final saved = <String>[];
    final editor = tester.widget<Editor>(find.byType(Editor));
    editor.onTextChange.stream.listen(saved.add);
    for (final key in 'greet(() => {\nconsole.log("Hi'.split('')) {
      await press(tester, state, key);
    }
    expect(shown(state), 'greet(() => {\n    console.log("Hi|")\n})');
    await tester.pump(pause);
    expect(saved.last, 'greet(() => {\n    console.log("Hi")\n})');
    for (final next in [
      'greet(() => {\n    console.log("Hi"|)\n})',
      'greet(() => {\n    console.log("Hi")|\n})',
      'greet(() => {\n    console.log("Hi")\n})|',
    ]) {
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(shown(state), next);
    }
  });

  testWidgets('a bracket closes after a word the keyboard composes',
      (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'alert|',
        composing: const TextRange(start: 0, end: 5));
    await press(tester, state, '(');
    expect(shown(state), 'alert(|)');
    await press(tester, state, '’');
    expect(shown(state), "alert('|')");
  });

  testWidgets('a pair is undone at once', (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'alert|');
    await tester.pump(const Duration(seconds: 1));
    await press(tester, state, '(');
    expect(shown(state), 'alert(|)');
    await tester.pump(const Duration(seconds: 1));
    state.undo();
    await tester.pumpAndSettle();
    expect(shown(state), 'alert|');
    state.redo();
    await tester.pumpAndSettle();
    expect(state.inController.text, 'alert()');
    state.inController.selection = const TextSelection.collapsed(offset: 6);
    await press(tester, state, ')');
    expect(shown(state), 'alert()|');
  });

  testWidgets('a pair closes in the editable part of a script', (tester) async {
    final state = await open(
        tester, 'html', '<script>\nif (a) {\n\n}\n</script>\n',
        region: EditorRegionOptions(start: 3, end: 5));
    final text = state.inController.text;
    await typeAt(tester, state, '|$text');
    await press(tester, state, '{');
    expect(shown(state), startsWith('{|}'));
  });

  testWidgets('a bracket is not closed if it is after the editable part',
      (tester) async {
    final state = await open(tester, 'javascript', 'if (a) \n  b();\n}\nc();\n',
        region: EditorRegionOptions(start: 0, end: 3));
    await typeAt(tester, state, 'if (a) |\n  b();');
    await press(tester, state, '{');
    expect(shown(state), 'if (a) {|\n  b();');
  });

  testWidgets('a selection is replaced, not closed', (tester) async {
    final state = await open(tester, 'javascript', 'a');
    await typeAt(tester, state, 'a + b|');
    state.inController.selection =
        const TextSelection(baseOffset: 0, extentOffset: 5);
    await press(tester, state, '(');
    expect(shown(state), '(|');
  });

  testWidgets('nothing closes without suggestions', (tester) async {
    final state = await open(tester, 'javascript', 'a', show: false);
    await typeAt(tester, state, 'log|');
    await press(tester, state, '(');
    expect(shown(state), 'log(|');
  });

  testWidgets('a value in CSS ends with a tap', (tester) async {
    final semantics = tester.ensureSemantics();
    final state = await open(tester, 'css', 'a');
    await typeAt(tester, state, 'h1 {\n  text-align: cen|\n}');
    await tester.tap(button);
    await tester.pump();
    expect(shown(state), 'h1 {\n  text-align: center|\n}');
    // The second tap of a double tap does nothing.
    expect(button, findsNothing);
    await tester.pump(pause);
    expect(suggestion, findsOneWidget);
    expect(find.bySemanticsLabel('Complete ;'), findsOneWidget);
    await tester.tap(suggestion);
    await tester.pump();
    expect(shown(state), 'h1 {\n  text-align: center;|\n}');
    await tester.pump(pause);
    await tester.tap(button);
    await tester.pump();
    expect(shown(state), 'h1 {\n  text-align: center;\n}|');
    semantics.dispose();
  });

  for (final (language, states) in [
    ('css', ['h1 {\n  content: "Hi|"\n}', 'h1 {\n  content: "Hi";|\n}']),
    ('javascript', ['log("Hi|")', 'log("Hi")|']),
  ]) {
    testWidgets('the button comes after typing a closing quote in $language',
        (tester) async {
      final state = await open(tester, language, 'a');
      await typeAt(tester, state, states.first);
      await press(tester, state, '"');
      expect(shown(state), states.first.replaceFirst('|"', '"|'));
      expect(button, findsNothing);
      await tester.pump(pause);
      await tester.tap(button);
      await tester.pump();
      expect(shown(state), states.last);
      await tester.pump(pause);
      // Moving the cursor is still not typing.
      state.inController.selection = const TextSelection.collapsed(offset: 6);
      await tester.pump(pause);
      expect(button, findsNothing);
    });
  }

  testWidgets('the end of a value goes away when typing on', (tester) async {
    final state = await open(tester, 'css', 'a');
    await typeAt(tester, state, 'h1 {\n  margin: 0|\n}');
    expect(button, findsNothing);
    await tester.pump(pause);
    expect(button, findsOneWidget);
    await press(tester, state, ' ');
    expect(button, findsNothing);
    await tester.pump(pause);
    expect(button, findsNothing);
    expect(shown(state), 'h1 {\n  margin: 0 |\n}');
  });

  testWidgets('the end of a tag comes right after its name', (tester) async {
    final state = await open(tester, 'html', 'a');
    await typeAt(tester, state, '<sec|');
    for (final next in ['<section|', '<section>|</section>']) {
      expect(suggestion, findsOneWidget);
      await tester.tap(suggestion);
      await tester.pumpAndSettle();
      expect(shown(state), next);
    }
    expect(suggestion, findsNothing);
    await tester.pump(pause);
    expect(button, findsNothing);
    await press(tester, state, '\n');
    expect(shown(state), '<section>\n    |\n</section>');
  });

  testWidgets('a tag is ended by typing on as well', (tester) async {
    final state = await open(tester, 'html', 'a');
    await typeAt(tester, state, '<p|');
    expect(suggestion, findsOneWidget);
    await press(tester, state, ' ');
    expect(suggestion, findsNothing);
    for (final key in 'class'.split('')) {
      await press(tester, state, key);
    }
    expect(suggestion, findsOneWidget);
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(shown(state), '<p class="|"');
  });

  testWidgets('a screen reader says which tag is added', (tester) async {
    final semantics = tester.ensureSemantics();
    final state = await open(tester, 'html', 'a');
    await typeAt(tester, state, '<p|');
    expect(find.bySemanticsLabel('Complete <p></p>'), findsOneWidget);
    semantics.dispose();
  });
}
