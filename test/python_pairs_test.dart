import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/editor/python_input.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'editor_test_helpers.dart';

/// Shows the cursor as `|`, and a selection between two of them.
String show(TextEditingValue value) {
  final TextSelection(:start, :end) = value.selection;
  final text = value.text.replaceRange(end, end, '|');
  return start == end ? text : text.replaceRange(start, start, '|');
}

TextEditingValue parse(String code) {
  final start = code.indexOf('|');
  final text = code.replaceFirst('|', '');
  final end = text.indexOf('|');
  return TextEditingValue(
      text: text.replaceFirst('|', ''),
      selection: TextSelection(
          baseOffset: start, extentOffset: end < 0 ? start : end));
}

/// What is there after typing [keys] in [code], where `<` is a backspace.
String type(String keys, [String code = '|']) {
  final engine = PythonInputEngine();
  var value = parse(code);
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
  return show(value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => TextMateHighlighterRegistry.instance.initialize());

  void check(String name, Map<String, String> cases) {
    for (final MapEntry(key: keys, value: wanted) in cases.entries) {
      test('$name: $keys', () => expect(type(keys), wanted));
    }
  }

  check('a clause stays with the block it is in line with', {
    'for i in x:\nif i:\nbreak\nelse:':
        'for i in x:\n    if i:\n        break\n    else:|',
    'while x:\nif i:\ny()\n<else:':
        'while x:\n    if i:\n        y()\n    else:|',
    'if a:\nif b:\npass\nelif c:':
        'if a:\n    if b:\n        pass\n    elif c:|',
    'def f():\ntry:\npass\nexcept E:':
        'def f():\n    try:\n        pass\n    except E:|',
    // There is no `if` of its own here.
    'for i in x:\ny()\nelse:': 'for i in x:\n    y()\nelse:|',
    'if a:\nif b:\npass\nelse:\npass\nelse:':
        'if a:\n    if b:\n        pass\n    else:\n        pass\nelse:|',
  });

  check('rows inside brackets line up', {
    'a = [\n1,\n2,\n3': 'a = [\n    1,\n    2,\n    3|\n]',
    'd = {\n"a": [\n1,\n2':
        'd = {\n    "a": [\n        1,\n        2|\n    ]\n}',
    'x = 1 + \\\n2 + \\\n3': 'x = 1 + \\\n    2 + \\\n    3|',
  });

  check('a closing bracket on a line of its own', {
    'a = [\n1,\n2\n]': 'a = [\n    1,\n    2\n]|',
    'a = [\n1\n<]': 'a = [\n    1\n]|',
    'a = [\n1]': 'a = [\n    1]|',
    'f(\ng(\n1\n)\n)': 'f(\n    g(\n        1\n    )\n)|',
  });

  check('quotes inside a string', {
    r"x = 'don\'t": r"x = 'don\'t|'",
    r"x = 'don\'t'": r"x = 'don\'t'|",
    r'x = "a\\"': r'x = "a\\"|',
    '"""Say "hi" now': '"""Say "hi" now|"""',
    '"""Say "hi" now"""': '"""Say "hi" now"""|',
    "'''It's": "'''It's|'''",
    '"""a"""': '"""a"""|',
    '""""""': '""""""|',
  });

  check('removing and typing a closing bracket again', {
    'print(len(x)<))': 'print(len(x))|',
    '[[1], [2]<]]': '[[1], [2]]|',
  });

  for (final (keys, code, wanted) in [
    ('(', 'print|"hi")', 'print(|"hi")'),
    ('[', 'x = |1, 2]', 'x = [|1, 2]'),
    ('(', '|x + 1', '(|x + 1'),
    // This one was missing.
    ('(', 'print|)', 'print(|)'),
    ('(', 'print(len|)', 'print(len(|))'),
    ('(', 'x = f| + 1', 'x = f(|) + 1'),
  ]) {
    test('an opening bracket before other code: $code',
        () => expect(type(keys, code), wanted));
  }

  for (final (keys, code, wanted) in [
    ('(', 'x = |name|', 'x = (|name|)'),
    ('"', 'x = |name|', 'x = "|name|"'),
    ('(y)', 'x = |name|', 'x = (y)|'),
    ('"', 'x = |a\nb|', 'x = "|'),
    ('"', "x = '|a|'", "x = '\"|'"),
  ]) {
    test('typing $keys over a selection: ${code.replaceAll('\n', ' ')}',
        () => expect(type(keys, code), wanted));
  }

  test('a bracket added inside of a pair gets its own closing one', () {
    final engine = PythonInputEngine();
    TextEditingValue key(TextEditingValue value, int caret, String key) =>
        engine.formatEditUpdate(
            value.copyWith(selection: TextSelection.collapsed(offset: caret)),
            TextEditingValue(
                text: value.text.replaceRange(caret, caret, key),
                selection: TextSelection.collapsed(offset: caret + 1)));
    var value = parse('|');
    for (final character in 'print(a + b'.split('')) {
      value = key(value, value.selection.extentOffset, character);
    }
    value = key(value, 'print('.length, '(');
    expect(show(value), 'print((|a + b)');
    value = key(value, 'print((a + b'.length, ')');
    expect(show(value), 'print((a + b)|)');
    value = key(value, 'print((a + b)'.length, ')');
    expect(show(value), 'print((a + b))|');
  });

  testWidgets('a pair is still known after undo and redo', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Editor(
                options: EditorOptions(),
                defaultLanguage: 'python',
                defaultValue: '',
                path: 'test.py'))));
    await settleEditor(tester);
    final state = tester.state<EditorState>(find.byType(Editor));
    final controller = state.inController;
    await tester.showKeyboard(find.byType(TextField).first);

    Future<void> send(String keys) async {
      for (final key in keys.split('')) {
        final caret = controller.selection.extentOffset;
        tester.testTextInput.updateEditingValue(TextEditingValue(
            text: controller.text.replaceRange(caret, caret, key),
            selection: TextSelection.collapsed(offset: caret + 1)));
        await settleEditor(tester);
      }
    }

    await send('print(');
    await send('a');
    await tester.pump(const Duration(seconds: 1));
    state.undo();
    await settleEditor(tester);
    expect(controller.text, 'print()');
    state.redo();
    await settleEditor(tester);
    await send(')');
    expect(controller.text, 'print(a)');
    expect(controller.selection.extentOffset, controller.text.length);
  });
}
