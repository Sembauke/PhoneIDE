import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/controller/custom_text_controller.dart';
import 'package:phone_ide/editor/editor_syntax_theme.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('custom themes remain independent of each other and the default',
      () async {
    final registry = TextMateHighlighterRegistry.createForTests();
    await registry.initialize();
    final light = _theme(0xFF101000);
    final dark = _theme(0xFFF0F000);
    const code = 'const value = 42;';

    TextSpan highlight(EditorSyntaxTheme? theme) => registry.buildTextSpan(
          text: code,
          language: 'JS',
          syntaxTheme: theme,
        );
    expect(
        _styleAt(highlight(light), code.indexOf('const')).color, light.keyword);
    expect(
        _styleAt(highlight(dark), code.indexOf('const')).color, dark.keyword);
    expect(_styleAt(highlight(light), code.indexOf('42')).color, light.number);
    expect(_styleAt(highlight(null), 0).color, const Color(0xFFE67E80));

    // Returning to an evicted theme must rebuild its engines without changing defaults.
    for (var i = 0; i < 12; i++) {
      final theme = _theme(0xFF202000 + i * 0x100);
      expect(_styleAt(highlight(theme), 0).color, theme.keyword);
    }
    expect(_styleAt(highlight(light), 0).color, light.keyword);
    expect(_styleAt(highlight(null), 0).color, const Color(0xFFE67E80));
  });

  test('plain fallback uses the requested foreground', () {
    final registry = TextMateHighlighterRegistry.createForTests(logger: (_) {});
    final theme = _theme(0xFF101000);
    for (final language in ['javascript', 'unknown']) {
      final span = registry.buildTextSpan(
        text: 'untouched text',
        language: language,
        syntaxTheme: theme,
        style: const TextStyle(fontSize: 19),
      );
      expect(span.toPlainText(), 'untouched text');
      expect(_styleAt(span, 0).color, theme.foreground);
      expect(_styleAt(span, 0).fontSize, 19);
    }
  });

  test('everforestDark highlights with its own distinct colors', () async {
    final registry = TextMateHighlighterRegistry.createForTests();
    await registry.initialize();
    const theme = EditorSyntaxTheme.everforestDark;
    const code = "if self.value == 3:\n    return 'hello' # comment";
    final span = registry.buildTextSpan(
      text: code,
      language: 'python',
      syntaxTheme: theme,
    );
    expect(_styleAt(span, 0).color, theme.keyword);
    expect(_styleAt(span, code.indexOf('==')).color, theme.operator);
    expect(_styleAt(span, code.indexOf('3')).color, theme.number);
    expect(_styleAt(span, code.indexOf('hello')).color, theme.string);
    expect(_styleAt(span, code.indexOf('# comment')).color, theme.comment);
  });

  test('every kind of CSS property name has the property color', () async {
    final registry = TextMateHighlighterRegistry.createForTests();
    await registry.initialize();
    const theme = EditorSyntaxTheme.everforestDark;
    const code = '.a {\n  --main: red;\n  margin: 0;\n'
        '  -webkit-appearance: none;\n  width: var(--space);\n}\n'
        '@media (max-width: 9px) {}';
    final span = registry.buildTextSpan(
      text: code,
      language: 'css',
      syntaxTheme: theme,
    );
    for (final name in [
      '--main',
      'margin',
      '-webkit-appearance',
      'width',
      '--space',
      'max-width',
    ]) {
      final start = code.indexOf(name);
      for (var i = start; i < start + name.length; i++) {
        expect(_styleAt(span, i).color, theme.property, reason: name);
      }
    }
    expect(_styleAt(span, code.indexOf(':')).color, theme.foreground);
  });

  group('code is grouped into colors as in VS Code', () {
    final registry = TextMateHighlighterRegistry.createForTests();
    setUpAll(registry.initialize);
    final theme = _theme(0xFF101000).copyWith(
      property: const Color(0xFF00000E),
      selector: const Color(0xFF00000F),
      controlKeyword: const Color(0xFF000010),
      constant: const Color(0xFF000011),
      regexp: const Color(0xFF000012),
      escape: const Color(0xFF000013),
      tagPunctuation: const Color(0xFF000014),
    );

    /// Checks the whole of the first occurrence of each key.
    void expectColors(
        String language, String code, Map<String, Color> expected) {
      final span = registry.buildTextSpan(
        text: code,
        language: language,
        syntaxTheme: theme,
      );
      for (final MapEntry(:key, :value) in expected.entries) {
        final start = code.indexOf(key);
        for (var i = start; i < start + key.length; i++) {
          expect(_styleAt(span, i).color, value, reason: '$key in $code');
        }
      }
    }

    test('CSS', () {
      expectColors('css', 'h2, .card:hover, #title::before {}', {
        'h2': theme.selector,
        ',': theme.foreground,
        '.card:hover': theme.selector,
        '#title::before': theme.selector,
      });
      expectColors('css', 'a:not([href="x"]) > b {}', {
        ':not': theme.selector,
        '(': theme.punctuation,
        '[': theme.punctuation,
        'href': theme.attribute,
        '"x"': theme.string,
        '>': theme.operator,
      });
      expectColors('css', 'a { margin: 0 auto 1.5rem 10%; color: #0a0a23 }', {
        'auto': theme.string,
        '1.5rem': theme.number,
        '10%': theme.number,
        '#0a0a23': theme.string,
      });
      expectColors(
          'css', 'a { width: calc(1px); font-family: Arial !important }', {
        'calc': theme.function,
        'Arial': theme.string,
        '!important': theme.keyword,
      });
      expectColors('css', '@media screen {}', {
        '@media': theme.controlKeyword,
        'screen': theme.string,
      });
      expectColors('css', '@keyframes spin {}', {
        '@keyframes': theme.controlKeyword,
        'spin': theme.variable,
      });
    });

    test('JavaScript, TypeScript and JSX', () {
      for (final language in ['js', 'ts', 'tsx', 'jsx']) {
        expectColors(
            language, r'const user = new Error(`a ${this.b}\n`, null, 4);', {
          'const': theme.keyword,
          'user': theme.constant,
          '=': theme.operator,
          'new': theme.keyword,
          'Error': theme.function,
          r'${': theme.keyword,
          'this': theme.keyword,
          r'\n': theme.escape,
          'null': theme.keyword,
          '4': theme.number,
        });
        expectColors(language, 'if (a) { return Object.keys({ b: /c+/ }); }', {
          'if': theme.controlKeyword,
          'a': theme.variable,
          'return': theme.controlKeyword,
          'Object': theme.variable,
          'keys': theme.function,
          'b': theme.variable,
          '/c': theme.regexp,
          '+': theme.escape,
        });
      }
      expectColors('ts', 'interface User { name: string }', {
        'interface': theme.keyword,
        'User': theme.type,
        'name': theme.variable,
        'string': theme.type,
      });
      expectColors('jsx', 'const a = <p className="b"><Card /></p>;', {
        '<': theme.tagPunctuation,
        'className': theme.attribute,
        '"b"': theme.string,
        'Card': theme.type,
      });
    });

    test('Python', () {
      expectColors('python', 'def add(self, step=None):\n  return len(step)', {
        'def': theme.keyword,
        'add': theme.function,
        'step': theme.variable,
        'None': theme.keyword,
        'return': theme.controlKeyword,
        'len': theme.function,
      });
      expectColors('python', 'class Dog(Animal):\n  x = greet(int("1"))', {
        'class': theme.keyword,
        'Dog': theme.type,
        'Animal': theme.type,
        // VS Code needs its Python extension for this one.
        'x': theme.variable,
        // Nothing here says what this is.
        'greet': theme.foreground,
        'int': theme.type,
      });
    });

    test('HTML', () {
      expectColors('html', '<p class="a">b &amp; c</p>', {
        '<': theme.tagPunctuation,
        'p': theme.tag,
        'class': theme.attribute,
        '"a"': theme.string,
        '>': theme.tagPunctuation,
        'b': theme.foreground,
        '&amp;': theme.keyword,
      });
      // An unknown or half-typed tag is not an error, but a stray `<` is.
      expectColors('html', '<foo>', {'foo': theme.tag});
      expectColors('html', '</di', {'di': theme.tag});
      expectColors('html', 'a < b', {'<': theme.invalid});
      expectColors('html', '<!-- a < b -->', {'a < b': theme.comment});
      const script = '<script>\na < b\n</script>';
      final span = registry.buildTextSpan(
          text: script, language: 'html', syntaxTheme: theme);
      expect(_styleAt(span, script.indexOf(' < ') + 1).color, theme.operator);
    });

    test('names with letters outside ASCII', () {
      for (final language in ['js', 'ts', 'tsx', 'jsx']) {
        expectColors(language, 'let número = été(名前.длина);', {
          'número': theme.variable,
          'été': theme.function,
          '名前': theme.variable,
          'длина': theme.variable,
        });
      }
      expectColors('python', 'def été(prénom, 値): pass\nintérieur = 1', {
        'été': theme.function,
        'prénom': theme.variable,
        '値': theme.variable,
        // Not the built-in `int` followed by something else.
        'intérieur': theme.variable,
      });
    });
  });

  test('the newer colors come from other colors unless given', () {
    final theme = _theme(0xFF101000);
    expect(theme.property, theme.variable);
    expect(theme.selector, theme.tag);
    expect(theme.controlKeyword, theme.keyword);
    expect(theme.constant, theme.type);
    expect(theme.regexp, theme.string);
    expect(theme.escape, theme.operator);
    expect(theme.tagPunctuation, theme.punctuation);
    for (final other in [
      theme.copyWith(selector: const Color(0xFF00FF00)),
      theme.copyWith(controlKeyword: const Color(0xFF00FF00)),
      theme.copyWith(constant: const Color(0xFF00FF00)),
      theme.copyWith(regexp: const Color(0xFF00FF00)),
      theme.copyWith(escape: const Color(0xFF00FF00)),
      theme.copyWith(tagPunctuation: const Color(0xFF00FF00)),
    ]) {
      expect(other, isNot(theme));
    }
    final changed = theme.copyWith(property: const Color(0xFF00FF00));
    expect(changed.property, const Color(0xFF00FF00));
    expect(changed.variable, theme.variable);
    expect(changed, isNot(theme));
    expect(changed.copyWith(property: theme.property), theme);
    expect(changed.copyWith(property: theme.property).hashCode, theme.hashCode);
  });

  test('custom token colors retain independent alpha with identical RGB',
      () async {
    final registry = TextMateHighlighterRegistry.createForTests();
    await registry.initialize();
    const rgb = Color(0xFF123456);
    final theme = EditorSyntaxTheme(
      foreground: rgb.withValues(alpha: .1),
      comment: rgb.withValues(alpha: .37),
      keyword: rgb.withValues(alpha: 0),
      string: rgb.withValues(alpha: .3),
      number: rgb.withValues(alpha: .4),
      type: rgb.withValues(alpha: .5),
      function: rgb.withValues(alpha: .6),
      tag: rgb.withValues(alpha: .7),
      attribute: rgb.withValues(alpha: .8),
      operator: rgb.withValues(alpha: .9),
      punctuation: rgb.withValues(alpha: .2),
      variable: rgb,
      invalid: rgb.withValues(alpha: .15),
      property: rgb.withValues(alpha: .25),
      selector: rgb.withValues(alpha: .35),
      controlKeyword: rgb.withValues(alpha: .45),
      constant: rgb.withValues(alpha: .55),
      tagPunctuation: rgb.withValues(alpha: .65),
    );
    const html = '<div class="box">text</div>\n'
        '<script>const value = 42; console.log("hello"); // comment\n</script>\n'
        '<style>.menu { color: red; }</style>';
    final span = registry.buildTextSpan(
      text: html,
      language: 'html',
      syntaxTheme: theme,
    );
    expect(span.toPlainText(), html);
    for (final entry in {
      'text': theme.foreground,
      'div': theme.tag,
      'class': theme.attribute,
      'box': theme.string,
      'const': theme.keyword,
      '42': theme.number,
      'value': theme.constant,
      '<': theme.tagPunctuation,
      'console': theme.variable,
      'log': theme.function,
      '// comment': theme.comment,
      '.menu': theme.selector,
      'red': theme.string,
      'color': theme.property,
      '(': theme.punctuation,
    }.entries) {
      expect(_styleAt(span, html.indexOf(entry.key)).color, entry.value,
          reason: 'The ${entry.key} token retains its exact custom color');
    }
    const python = 'if self.value == 3:\n    return "hello" # comment';
    final py = registry.buildTextSpan(
      text: python,
      language: 'python',
      syntaxTheme: theme,
    );
    expect(py.toPlainText(), python);
    expect(_styleAt(py, 0).color, theme.controlKeyword);
    expect(_styleAt(py, python.indexOf('self')).color, theme.keyword);
    expect(_styleAt(py, python.indexOf('==')).color, theme.operator);
    expect(_styleAt(py, python.indexOf('3')).color, theme.number);
    expect(_styleAt(py, python.indexOf('hello')).color, theme.string);
    expect(_styleAt(py, python.indexOf('# comment')).color, theme.comment);
  });

  test(
      'custom punctuation colors bare brackets but preserves literal tokens in strings/comments',
      () async {
    final registry = TextMateHighlighterRegistry.createForTests();
    await registry.initialize();
    final theme = _theme(0xFF101000);
    const code = 'console.log([1, {a: 2}]);\nconst text = "([{}])"; // ([{}])';
    final custom = registry.buildTextSpan(
      text: code,
      language: 'js',
      syntaxTheme: theme,
    );
    final defaultSpan = registry.buildTextSpan(text: code, language: 'js');
    final stringStart = code.indexOf('"');
    final commentStart = code.indexOf('//');
    for (var i = 0; i < code.length; i++) {
      if (!'()[]{}'.contains(code[i])) continue;
      expect(
        _styleAt(custom, i).color,
        i >= commentStart
            ? theme.comment
            : i > stringStart
                ? theme.string
                : theme.punctuation,
      );
    }
    expect(_styleAt(defaultSpan, code.indexOf('(')).color,
        EditorSyntaxTheme.everforestDark.punctuation);
    expect(custom.toPlainText(), code);
  });

  testWidgets(
      'controllers preserve composition and live themes without editing text',
      (tester) async {
    final registry = TextMateHighlighterRegistry.instance;
    registry.configureForTests();
    await tester.runAsync(registry.initialize);
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (value) {
      context = value;
      return const SizedBox();
    })));
    final light = _theme(0xFF101000);
    final dark = _theme(0xFFF0F000);
    final first = TextEditingControllerIDE(language: 'js', syntaxTheme: light);
    final second = TextEditingControllerIDE(language: 'js', syntaxTheme: dark);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    const code = 'const value = "hello";';
    const editingValue = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: 15),
      composing: TextRange(start: 3, end: 15),
    );
    first.value = editingValue;
    second.text = code;

    TextSpan render(TextEditingControllerIDE controller,
            {bool composing = true}) =>
        controller.buildTextSpan(
          context: context,
          style: const TextStyle(
              fontSize: 18, decoration: TextDecoration.lineThrough),
          withComposing: composing,
        );
    final firstSpan = render(first);
    expect(firstSpan.toPlainText(), code);
    for (var i = 0; i < code.length; i++) {
      final style = _styleAt(firstSpan, i);
      expect(style.decoration!.contains(TextDecoration.underline),
          i >= 3 && i < 15);
      expect(style.decoration!.contains(TextDecoration.lineThrough), isTrue);
      expect(style.fontSize, 18);
    }
    expect(_styleAt(firstSpan, 0).color, light.keyword);
    expect(_styleAt(render(second), 0).color, dark.keyword);
    expect(_styleAt(render(first, composing: false), 4).decoration,
        TextDecoration.lineThrough);

    var changes = 0;
    first.addListener(() => changes++);
    first.syntaxTheme = dark;
    expect(changes, 1);
    expect(first.value, editingValue);
    expect(_styleAt(render(first), 0).color, dark.keyword);
    first.syntaxTheme = _theme(0xFFF0F000);
    expect(changes, 1);
    first.syntaxTheme = null;
    expect(_styleAt(render(first), 0).color, const Color(0xFFE67E80));
    expect(first.value, editingValue);
  });
}

EditorSyntaxTheme _theme(int base) => EditorSyntaxTheme(
      foreground: Color(base + 1),
      comment: Color(base + 2),
      keyword: Color(base + 3),
      string: Color(base + 4),
      number: Color(base + 5),
      type: Color(base + 6),
      function: Color(base + 7),
      tag: Color(base + 8),
      attribute: Color(base + 9),
      operator: Color(base + 10),
      punctuation: Color(base + 11),
      variable: Color(base + 12),
      invalid: Color(base + 13),
    );

TextStyle _styleAt(TextSpan span, int position) {
  var offset = 0;
  TextStyle? result;
  void visit(TextSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    final length = span.text?.length ?? 0;
    if (position >= offset && position < offset + length) result = style;
    offset += length;
    for (final child in span.children ?? const <InlineSpan>[]) {
      if (child is TextSpan) visit(child, style);
    }
  }

  visit(span, const TextStyle());
  return result ?? (throw StateError('No text at $position'));
}
