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
    'while x:\nif a: b()\nelse:': 'while x:\n    if a: b()\n    else:|',
    'for i in x:\nif i:\npass\n# no\nelse:':
        'for i in x:\n    if i:\n        pass\n    # no\n    else:|',
    'if x:\nif i:\npass\n\nelif y:':
        'if x:\n    if i:\n        pass\n\n    elif y:|',
    'match x:\ncase 1:\nmatch y:\ncase 2:\npass\ncase 3:':
        'match x:\n    case 1:\n        match y:\n            case 2:\n'
            '                pass\n            case 3:|',
    'try:\nif a:\nb()\nelse:\nc()\nfinally:':
        'try:\n    if a:\n        b()\n    else:\n        c()\nfinally:|',
    'try:\na()\nexcept:\nb()\nelse:\nc()\nfinally:':
        'try:\n    a()\nexcept:\n    b()\nelse:\n    c()\nfinally:|',
    'try:\nif a:\nb()\nexcept ValueError:':
        'try:\n    if a:\n        b()\nexcept ValueError:|',
    'try:\na()\nexcept* ValueError:': 'try:\n    a()\nexcept* ValueError:|',
    // Nothing goes after an `except` without a name.
    'try:\ntry:\na()\nexcept:\nb()\nexcept ValueError:':
        'try:\n    try:\n        a()\n    except:\n        b()\n'
            'except ValueError:|',
    // These are names here.
    'match x:\ncase 1:\nmatch = 2\ncase 2:':
        'match x:\n    case 1:\n        match = 2\n    case 2:|',
    // This one belongs to the value.
    'if a:\nx = (\n1\nif a\nelse 2':
        'if a:\n    x = (\n        1\n        if a\n        else 2|\n    )',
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

  check('the row after a statement of several rows', {
    'print("a",\n"b")\nx': 'print("a",\n    "b")\nx|',
    'if (a and\nb):\nx': 'if (a and\n    b):\n    x|',
    'def f():\nreturn g(1,\n2)\nx': 'def f():\n    return g(1,\n        2)\nx|',
  });

  for (final (code, wanted) in [
    ('def f():\n    g("""\nHi\n""")|', 'def f():\n    g("""\nHi\n""")\n    |'),
    ('a = [\n    1,\n|\n]', 'a = [\n    1,\n\n    |\n]'),
    (
      'a = [\n    [1,\n        2],|\n]',
      'a = [\n    [1,\n        2],\n    |\n]'
    ),
    ('f([\n    1\n], [|2, 3])', 'f([\n    1\n], [\n    |2, 3])'),
    (
      'd = {\n    "a": """\nhi\n""",|\n}',
      'd = {\n    "a": """\nhi\n""",\n    |\n}'
    ),
  ]) {
    test('Enter in ${code.replaceAll('\n', '⏎')}',
        () => expect(type('\n', code), wanted));
  }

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
    ("'", 'x = "Say |hi|"', 'x = "Say \'|hi|\'"'),
    ("'", '# Say |hi|', "# Say '|hi|'"),
  ]) {
    test('typing $keys over a selection: ${code.replaceAll('\n', ' ')}',
        () => expect(type(keys, code), wanted));
  }

  for (final (keys, code, wanted) in [
    ('1)', 'print(|)', 'print(1)|'),
    ('x))', 'print(len(|))', 'print(len(x))|'),
    ('hi")', 'print("|")', 'print("hi")|'),
    (']', 'a = [\n    1\n|\n]', 'a = [\n    1\n]|'),
    (')', 'print(1|)\nitems = [', 'print(1)|\nitems = ['),
    ('"""', 'x = """a|"""', 'x = """a"""|'),
    (')', 'print(1|); items = [', 'print(1)|; items = ['),
    (']', 'print([1|]', 'print([1]|'),
    (')', 'x = f"{len(a|)}"', 'x = f"{len(a)|}"'),
    ("'", 'x = f"{a[\'b|\']}"', 'x = f"{a[\'b\'|]}"'),
    ('"""', r'x = """a\"""b|"""', r'x = """a\"""b"""|'),
    // These are needed.
    (')', 'f(\n    2|\n)', 'f(\n    2)|\n)'),
    ('))', 'print(len(x|)', 'print(len(x))|'),
    (')', 'print((a|)\nx = 1', 'print((a)|)\nx = 1'),
    (')', "print('(|)')", "print('()|)')"),
    ('"', r'x = "a\|"', r'x = "a\"|"'),
  ]) {
    test('typing $keys where code has a closing one: $code',
        () => expect(type(keys, code), wanted));
  }

  check('a closing bracket in a comment or string leaves the next line alone', {
    'print(\na,  # one (uno)': 'print(\n    a,  # one (uno)|\n)',
    'x = [\n1,  # see [1]': 'x = [\n    1,  # see [1]|\n]',
    'x = [\n# a [b]': 'x = [\n    # a [b]|\n]',
  });

  for (final (code, wanted) in [
    ('print(len|))', 'print(len(|))'),
    ('print(int(input|)))', 'print(int(input(|)))'),
    ('print(len|)', 'print(len(|))'),
    ('print(len|)\nprint(1)', 'print(len(|))\nprint(1)'),
  ]) {
    test('an opening bracket in $code', () => expect(type('(', code), wanted));
  }

  check('quotes in and after a string', {
    'x = """a""""""b"""': 'x = """a""""""b"""|',
    // A keyboard that adds curly quotes adds them on both sides.
    "x = 'don’t'": "x = 'don’t'|",
    'x = ‘hi’': "x = 'hi'|",
    'x = “hi”': 'x = "hi"|',
  });

  test('the spaces in a string stay when the cursor leaves them', () {
    const value = TextEditingValue(
        text: 'x = """a\n    \nb"""',
        selection: TextSelection.collapsed(offset: 13));
    final result = PythonInputEngine().formatEditUpdate(value,
        value.copyWith(selection: const TextSelection.collapsed(offset: 0)));
    expect(result.text, value.text);
  });

  for (final (added, closing) in [('(', ')'), ('"', '"')]) {
    test('a $added in code that became a comment is text', () {
      final engine = PythonInputEngine();
      var value = _insert(engine, TextEditingValue.empty, 0, added);
      value = _insert(engine, value, 0, '#');
      value = _insert(engine, value, 2, closing);
      expect(value.text, '#$added$closing$closing');
    });
  }

  test('a curly quote closes what a curly quote opened', () {
    final engine = PythonInputEngine();
    var value = engine.formatEditUpdate(
        const TextEditingValue(
            text: 'a b',
            selection: TextSelection(baseOffset: 2, extentOffset: 3)),
        const TextEditingValue(
            text: 'a “', selection: TextSelection.collapsed(offset: 3)));
    expect(value.text, 'a "b"');
    value = _insert(engine, value, 4, '”');
    expect(value.text, 'a "b"');
    expect(value.selection.extentOffset, 5);
    value = _insert(engine, engine.backspace(value), 4, '”');
    expect(value.text, 'a "b"');
  });

  test('a clause that is indented by hand stays there', () {
    final engine = PythonInputEngine();
    const code = 'if a:\n    b\nelse';
    var value = engine.indent(const TextEditingValue(
        text: code, selection: TextSelection.collapsed(offset: code.length)));
    value = _insert(engine, value, value.text.length, ':');
    expect(value.text, 'if a:\n    b\n    else:');
  });

  test('a pair is still known after undoing a lot', () {
    final engine = PythonInputEngine();
    final first = _insert(engine, TextEditingValue.empty, 0, '(');
    var value = first;
    for (var i = 0; i < 300; i++) {
      value = _insert(engine, value, 0, 'a');
    }
    engine.restore(value, first);
    expect(engine.backspace(first).text, '');
  });

  test('a closing bracket after the editable part is not gone past', () {
    const value = TextEditingValue(
        text: 'print(x)', selection: TextSelection.collapsed(offset: 7));
    final result = PythonInputEngine().formatEditUpdate(
        value,
        const TextEditingValue(
            text: 'print(x))', selection: TextSelection.collapsed(offset: 8)),
        editableStart: 6,
        editableEnd: 7);
    expect(result.text, 'print(x))');
    expect(result.selection.extentOffset, 8);
  });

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

/// Moves the cursor to [at] and types [text].
TextEditingValue _insert(
    PythonInputEngine engine, TextEditingValue value, int at, String text) {
  final moved = engine.formatEditUpdate(
      value, value.copyWith(selection: TextSelection.collapsed(offset: at)));
  return engine.formatEditUpdate(
      moved,
      TextEditingValue(
          text: moved.text.replaceRange(at, at, text),
          selection: TextSelection.collapsed(offset: at + text.length)));
}
