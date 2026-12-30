import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../editor_test_helpers.dart';

const theme = EditorSyntaxTheme.everforestDark;
final function = theme.function;
final type = theme.type;
final variable = theme.variable;
final constant = theme.constant;

final registry = TextMateHighlighterRegistry.createForTests();

/// The color of each character in [span].
List<Color?> colorsOf(TextSpan span) {
  final colors = <Color?>[];
  void visit(InlineSpan span, Color? inherited) {
    if (span is! TextSpan) return;
    final color = span.style?.color ?? inherited;
    colors.addAll(List.filled(span.text?.length ?? 0, color));
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, color);
    }
  }

  visit(span, null);
  return colors;
}

/// Checks the colors of the names between `«` and `»` in [marked], in order.
void check(String language, String marked, List<Color> expected) {
  final code = marked.replaceAll(RegExp('[«»]'), '');
  final colors = colorsOf(registry.buildTextSpan(
      text: code, language: language, syntaxTheme: theme));
  final names = RegExp('«(.*?)»').allMatches(marked).toList();
  expect(names, hasLength(expected.length));
  for (final (i, name) in names.indexed) {
    final start = name.start - 2 * i;
    for (var at = start; at < start + name[1]!.length; at++) {
      expect(colors[at], expected[i], reason: '${name[1]} (${i + 1}) in $code');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(registry.initialize);

  // The four languages share these.
  for (final language in ['js', 'jsx', 'ts', 'tsx']) {
    group(language, () {
      void test_(String name, String marked, List<Color> expected) =>
          test(name, () => check(language, marked, expected));

      test_(
          'constants keep their color where they are used',
          'for (const [«i», «ok»] of list) {\n  if («ok») go(«i»);\n}\n'
              'const «a» = 1, { «b», c: «d» } = x;\nlet «e» = [«a», «b», «d»];',
          [
            constant, constant, constant, constant, constant, constant, //
            constant, variable, constant, constant, constant,
          ]);
      test_(
          'let, var and parameters are variables, also in capitals',
          'let «MAX» = 1;\nfunction f(«LOW», «b» = «MAX») { return «LOW» + «b»; }',
          [variable, variable, variable, variable, variable, variable]);
      test_(
          'a name is what the innermost scope says',
          'const n = 1;\nfunction f(n) { return «n»; }\n'
              'const g = n => «n»;\nconst h = (n) => { «n»; };\n«n»;\n'
              'try {} catch (n) { «n»; }\n{ let n; «n»; }',
          [variable, variable, variable, constant, variable, variable]);
      test_(
          'functions passed by name',
          'button.on("click", «save»);\nfunction «save»() {}\n'
              'const «load» = async () => {};\nlist.map(«load»);\n'
              'const «again» = «load»;\nconst «bound» = «save».bind(null);',
          [
            function, function, function, function, function, function, //
            function, function,
          ]);
      test_(
          'an arrow function ends with its expression',
          'const x = 1;\nconst f = x => x + 1\nlog(«x»)\nf(x => x, «x»);',
          [constant, constant]);
      test_(
          'classes',
          'class «Dog» extends Pet {}\nconst rex = new «Dog»();\n'
              'use(«Dog», «rex»);\nnew «Date»();\nlist.map(«Number»);',
          [type, type, type, constant, type, type]);
      test_(
          'members of the file\'s own classes and objects',
          'class A {\n  go() { on(this.«go»); }\n  get «size»() { return 1; }\n}\n'
              'const a = new A();\non(a.«go»);\n'
              'const o = { «run»: () => 1, LOW: 1, «b»: a };\n'
              'on(o.«run», o.«LOW»);',
          [
            function, variable, function, function, variable, function, //
            variable,
          ]);
      test_(
          'the name of a property is not the value',
          'const count = 1;\nconst show = () => 1;\n'
              'use({ «count», «show», «click»: show, x: «count» });',
          [variable, function, function, constant]);
      test_(
          'global names',
          'on(«parseInt», «document», window.«alert»);\nconst alert = 1;\n«alert»;',
          [function, variable, function, constant]);
      test_('hooks', 'const [«n», «setN»] = useState(0);\non(«setN», «n»);',
          [constant, function, function, constant]);
      test_('names in templates and calls',
          'const a = 1;\nconst b = `x \${«a»} a`;\n«a»();', [constant, function]);
      test_('a promise gives functions',
          'new Promise((«done», «fail») => wait(«done»));',
          [function, function, function]);
      test_('unfinished code', 'const a = 1;\nfoo(«a», { b: [«a»\nif («a») {',
          [constant, constant, constant]);
    });
  }

  for (final language in ['jsx', 'tsx']) {
    test('$language in tags', () {
      check(
          language,
          'const n = 1;\nconst go = () => 1;\n'
          'const el = <p id={«n»} onClick={«go»}>n {«n»}</p>;',
          [constant, function, constant]);
    });
  }

  for (final language in ['ts', 'tsx']) {
    group('$language types', () {
      void test_(String name, String marked, List<Color> expected) =>
          test(name, () => check(language, marked, expected));

      test_(
          'enums',
          'enum «Dir» { Up }\nuse(«Dir», «Dir».«Up»);',
          [type, type, type, constant]);
      test_(
          'parameters with a type of the file',
          'interface P {\n  readonly «id»: number;\n  go: () => void;\n  n: number;\n}\n'
              'function f(p: P, { «go», «n» }: P, cb: (x: P) => void) {\n'
              '  use(p.«id», p.«go», «go», «n», «cb»);\n}',
          [
            constant, function, variable, constant, function, function, //
            variable, function,
          ]);
      test_(
          'arrow functions with a type',
          'const n = 1;\nexport const «make» = (\n  n: number\n): (() => void) => {\n'
              '  use(«n»);\n};\nuse(«make», «n»);',
          [function, variable, function, constant]);
      test_('as const', 'const a = [1] as «const»;', [type]);
      test_(
          'members from the constructor',
          'class A {\n  constructor(private readonly id: string, public n = 1) {}\n'
              '  f() { return this.«id» + this.«n»; }\n}',
          [constant, variable]);
    });
  }

  test('a JavaScript function with members for this is a class', () {
    check('js', 'function «Dog»() { this.name = 1; }\nnew «Dog»();',
        [type, type]);
    check('ts', 'function «Dog»() { this.name = 1; }\nnew «Dog»();',
        [function, function]);
  });

  test('scripts in a page share their names', () {
    check(
        'html',
        '<script>\nconst n = 1;\n</script>\n<p title="n">n</p>\n'
            '<script>\nif («n») { let n; «n»; }\n</script>',
        [constant, variable]);
    // As in VS Code, that goes for modules too, where the first one counts.
    check(
        'html',
        '<script type="module">\nconst n = () => 1;\n</script>\n'
            '<script type="module">\nconst n = 2;\n«n»;\n</script>',
        [function]);
  });

  test('CSS in a page has no names', () {
    const code = '<style>\nbody { overflow: scroll; }\n'
        '@media print { a { color: red; } }\n</style>\n'
        '<p style="overflow: scroll">';
    final colors =
        colorsOf(registry.buildTextSpan(text: code, language: 'html'));
    for (final word in ['scroll;', 'print', 'scroll"']) {
      expect(colors[code.indexOf(word)], isNot(function), reason: word);
    }
  });

  test('a method that is only just started', () {
    for (final language in ['js', 'jsx', 'ts', 'tsx']) {
      for (final code in [
        'class A { foo() { return this.foo; } *',
        'class A { foo() { return this.foo; } static async *',
        'const a = { foo() { return a.foo; }, *',
      ]) {
        registry.buildTextSpan(text: code, language: language);
      }
    }
  });

  test('a new declaration recolors the lines that use it', () {
    final highlighter = registry.highlighterFor('js')!;
    Color? ok(String code) => colorsOf(highlighter.buildTextSpan(code))[
        code.lastIndexOf('ok')];

    expect(ok('let ok = 1;\n\nif (ok) {}'), variable);
    expect(ok('const ok = 1;\n\nif (ok) {}'), constant);
    expect(highlighter.linesRetokenized, lessThan(3));
    expect(ok('const ok = () => 1;\n\nif (ok) {}'), function);
  });

  testWidgets('regions are highlighted as parts of the file', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(TextMateHighlighterRegistry.instance.initialize);
    final key = GlobalKey<EditorState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Editor(
          key: key,
          defaultLanguage: 'html',
          defaultValue: '<script>\nconst ok = 1;\nif (ok) {}\n/* a\nb */\n'
              'mine;\n</script>\n<p>ok</p>',
          path: 'names.html',
          options: EditorOptions(
            regionOptions: EditorRegionOptions(start: 2, end: 5),
          ),
        ),
      ),
    ));
    await settleEditor(tester);
    final state = key.currentState!;

    Color? colorOf(TextEditingController controller, String text) {
      final field = find.byWidgetPredicate(
          (w) => w is EditableText && w.controller == controller);
      final span = tester
          .state<EditableTextState>(field)
          .renderEditable
          .text! as TextSpan;
      return colorsOf(span)[controller.text.indexOf(text)];
    }

    final inside = state.inController;
    final after = state.afterController;
    expect(inside.text, startsWith('if (ok)'));
    expect(colorOf(inside, 'ok'), constant);
    expect(after.text, startsWith('b */'));
    expect(colorOf(after, 'b */'), theme.comment);
    expect(colorOf(after, 'mine'), variable);

    inside.text = 'const mine = () => 1;';
    await tester.pump();
    expect(colorOf(after, 'mine'), function);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
