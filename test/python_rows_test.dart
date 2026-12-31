import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/editor/python_input.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'editor_test_helpers.dart';

/// Reads the cursor from `|`, or a selection from two of them.
TextEditingValue _read(String code) {
  final start = code.indexOf('|');
  final rest = code.replaceFirst('|', '');
  final end = rest.indexOf('|');
  return TextEditingValue(
      text: rest.replaceFirst('|', ''),
      selection: TextSelection(
          baseOffset: start, extentOffset: end < 0 ? start : end));
}

String _show(TextEditingValue value) => value.text.replaceRange(
    value.selection.extentOffset, value.selection.extentOffset, '|');

/// Types [keys] one by one, where `<` is a Backspace.
String _type(String code, String keys) {
  final engine = PythonInputEngine();
  var value = _read(code);
  for (final key in keys.split('')) {
    final TextSelection(:start, :end) = value.selection;
    value = key == '<'
        ? engine.backspace(value)
        : engine.formatEditUpdate(
            value,
            TextEditingValue(
                text: value.text.replaceRange(start, end, key),
                selection: TextSelection.collapsed(offset: start + 1)));
  }
  return _show(value);
}

String _paste(String code, String text) =>
    PythonInputEngine().paste(_read(code), text).text;

const _mixed = 'def a():\n  b()\n\ndef c():\n    for i in d:\n        if i:\n'
    '            e()';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => TextMateHighlighterRegistry.instance.initialize());
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('typing', () {
    for (final (name, code, keys, expected) in [
      (
        'a # in the string of a case',
        'match t:\n    case "#":\n        a()|',
        '\ncase ".":',
        'match t:\n    case "#":\n        a()\n    case ".":|'
      ),
      (
        'a clause with a bracket right after it',
        'if a:\n    b()|',
        '\nelif(c',
        'if a:\n    b()\nelif(c|)'
      ),
      (
        'Enter after a return with a comment',
        'def f():\n    if a:\n        return 1  # b|',
        '\nc',
        'def f():\n    if a:\n        return 1  # b\n    c|'
      ),
      (
        'Enter after a return in a block of another width',
        'def f():\n    if a:\n         return 1|',
        '\nb',
        'def f():\n    if a:\n         return 1\n    b|'
      ),
      (
        'Enter above a body of another width',
        'if a:\n\tb\n\tc\nif d:\n    if e:|\n        f',
        '\ng',
        'if a:\n\tb\n\tc\nif d:\n    if e:\n        g|\n        f'
      ),
      ('Enter in front of a space', 'if a:| b()', '\n', 'if a:\n    |b()'),
      (
        'Enter between the spaces of a string',
        'a = """\n  |  b\n"""',
        '\n',
        'a = """\n  \n|  b\n"""'
      ),
      (
        'Enter after an item over several rows',
        'a = [\n    b +\n        c,|\n]',
        '\n',
        'a = [\n    b +\n        c,\n    |\n]'
      ),
      (
        'Enter after an item that starts next to the bracket',
        'a = f(b, c +\n      d,|)',
        '\n',
        'a = f(b, c +\n      d,\n      |)'
      ),
      (
        'Backspace in code with two widths',
        '$_mixed|',
        '\n<',
        '$_mixed\n        |'
      ),
      (
        'an empty row in a block',
        'def f():\n    a()\n|\n    b()',
        'c',
        'def f():\n    a()\n    c|\n    b()'
      ),
      (
        'an empty row below a header',
        'def f():\n|\n\nf()',
        'a',
        'def f():\n    a|\n\nf()'
      ),
      (
        'an empty row after a block',
        'def f():\n    a()\n|\nf()',
        'b',
        'def f():\n    a()\nb|\nf()'
      ),
      (
        'a row that was emptied by hand',
        'def f():\n    a()\n    |\n    b()',
        '<def g():',
        'def f():\n    a()\ndef g():|\n    b()'
      ),
    ]) {
      test(name, () => expect(_type(code, keys), expected));
    }
  });

  group('pasting', () {
    for (final (name, code, text, expected) in [
      (
        'complete rows below a header',
        'def f():\n|\nf()',
        '    a = 1\n    return a',
        'def f():\n    a = 1\n    return a\nf()'
      ),
      (
        'complete rows after a block',
        'def f():\n    a()\n|',
        '    b()\n',
        'def f():\n    a()\n    b()\n'
      ),
      (
        'rows without indentation on an empty row in a block',
        'def f():\n|\n    return a',
        'a = 1\nb = 2',
        'def f():\n    a = 1\n    b = 2\n    return a'
      ),
      (
        'over the last row of a block',
        'if a:\n|    b()\n|else:\n    c()',
        '    d()\n',
        'if a:\n    d()\nelse:\n    c()'
      ),
      (
        'rows from the first letter on',
        'def f():\n    |',
        'if a:\n        b()\n    c()',
        'def f():\n    if a:\n        b()\n    c()'
      ),
      (
        'rows with the end of the row above',
        'def f():\n    if a:\n        b()|',
        '\n    if c:\n        d()',
        'def f():\n    if a:\n        b()\n    if c:\n        d()'
      ),
      (
        'the end of a header with its body',
        'def f()|',
        ':\n    return 1',
        'def f():\n    return 1'
      ),
      (
        'rows on an empty row of a string',
        'a = """\n|\n"""',
        '  b\n    c',
        'a = """\n  b\n    c\n"""'
      ),
    ]) {
      test(name, () => expect(_paste(code, text), expected));
    }
  });

  test('dedent brings back what indent moved', () {
    final engine = PythonInputEngine();
    final value = _read('if a:\n    |b\n    c|\n    d');
    final indented = engine.indent(value);
    expect(indented.text, 'if a:\n        b\n        c\n    d');
    expect(engine.dedent(indented), value);
  });

  test('converting keeps blocks of different widths apart', () {
    final value = _read('|def f():\n  if a:\n    b()\n\ndef g():\n    if c:\n'
        '        d()\n    if e:\n        h()\n');
    expect(
        PythonInputEngine()
            .convertIndentation(value, indentSize: 2, usesTabs: false)
            .text,
        'def f():\n  if a:\n    b()\n\ndef g():\n  if c:\n    d()\n  if e:\n'
        '    h()\n');
  });

  group('in the editor', () {
    Future<EditorState> open(WidgetTester tester, String code,
        {EditorRegionOptions? region}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Editor(
                  options: EditorOptions(regionOptions: region),
                  defaultLanguage: 'python',
                  defaultValue: code,
                  path: 'test.py'))));
      await settleEditor(tester);
      return tester.state<EditorState>(find.byType(Editor));
    }

    testWidgets('an empty part of a lesson has the level of its block',
        (tester) async {
      final state = await open(tester, 'def f():\n\n    return 0',
          region: EditorRegionOptions(start: 1, end: 3));
      state.inController.selection = const TextSelection.collapsed(offset: 0);
      state.paste('a = 1\nb = 2');
      await settleEditor(tester);
      expect(state.beforeController.text, 'def f():');
      expect(state.inController.text, '    a = 1\n    b = 2');
      expect(state.afterController.text, '    return 0');
    });

    testWidgets('the spaces that a row had stay when the cursor leaves',
        (tester) async {
      final state = await open(tester, 'def f():\n    a()\n    \nf()');
      final controller = state.inController;
      await tester.showKeyboard(find.byType(TextField).first);
      controller.selection = const TextSelection.collapsed(offset: 21);
      await tester.pump();
      tester.testTextInput.updateEditingValue(controller.value
          .copyWith(selection: const TextSelection.collapsed(offset: 0)));
      await settleEditor(tester);
      expect(controller.text, 'def f():\n    a()\n    \nf()');
    });

    testWidgets('one pasted row gets the level of the cursor', (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => switch (call.method) {
                'Clipboard.getData' => {'text': '    b()'},
                'Clipboard.hasStrings' => {'value': true},
                _ => null,
              });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final state = await open(tester, 'def f():\n    a()\n    ');
      await tester.showKeyboard(find.byType(TextField).first);
      state.inController.selection = const TextSelection.collapsed(offset: 21);
      await tester
          .state<EditableTextState>(find.byType(EditableText).first)
          .pasteText(SelectionChangedCause.toolbar);
      await settleEditor(tester);
      expect(state.inController.text, 'def f():\n    a()\n    b()');
    });

    testWidgets('odd spaces in a string are no reason to paste as it is',
        (tester) async {
      final state = await open(tester, 'def f():\n    ');
      state.inController.selection = const TextSelection.collapsed(offset: 13);
      state.paste('a = """\n\u3000b\n"""\nprint(a)');
      await settleEditor(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(state.inController.text,
          'def f():\n    a = """\n\u3000b\n"""\n    print(a)');
    });
  });
}
