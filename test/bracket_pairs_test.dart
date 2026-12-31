import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/editor/bracket_pairs.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => TextMateHighlighterRegistry.instance.initialize());

  /// [typed] at the `|` in [code], where `⌫` is Backspace.
  String type(String language, String code, String typed) {
    final caret = code.indexOf('|');
    final text = code.replaceFirst('|', '');
    final isBackspace = typed == '⌫';
    final start = isBackspace ? caret - 1 : caret;
    final inserted = isBackspace ? '' : typed;
    final next = TextEditingValue(
        text: text.replaceRange(start, caret, inserted),
        selection: TextSelection.collapsed(offset: start + inserted.length));
    final result = TextMateHighlighterRegistry.instance
        .highlighterFor(language)!
        .tokenize(text);
    final TextEditingValue(text: after, :selection) =
        BracketPairs(language, text, result.lines, result.tokens).format(
                TextEditingValue(
                    text: text,
                    selection: TextSelection.collapsed(offset: caret)),
                next) ??
            next;
    return after.replaceRange(
        selection.extentOffset, selection.extentOffset, '|');
  }

  void check(String language, List<(String, String, String)> cases) {
    for (final (code, typed, expected) in cases) {
      test('$language: $typed in $code'.replaceAll('\n', '⏎'),
          () => expect(type(language, code, typed), expected));
    }
  }

  check('javascript', [
    ('|', '(', '(|)'),
    ('log|', '(', 'log(|)'),
    ('a = |', '[', 'a = [|]'),
    ('a = |;', '{', 'a = {|};'),
    ('log(|)', '"', 'log("|")'),
    ('log(|)', "'", "log('|')"),
    ('log(|)', '`', 'log(`|`)'),
    ('log(|)', '“', 'log("|")'),
    ('log(|)', '’', "log('|')"),
    ('a = b|', '`', 'a = b`|`'),
    ('[1, |]', '{', '[1, {|}]'),
    ('if (a) |', '{', 'if (a) {|}'),
    ('a.b(() => |)', '{', 'a.b(() => {|})'),
    ('a = {\n  b: |\n}', '[', 'a = {\n  b: [|]\n}'),
    // Around code that is there.
    ('|a + b', '(', '(|a + b'),
    ('log(|"a")', '(', 'log((|"a")'),
    ('|"a"', '"', '"|"a"'),
    // One that closes it is there already.
    ('log| a);', '(', 'log(| a);'),
    ('if (a) |\n  b();\n}', '{', 'if (a) {|\n  b();\n}'),
    ('if (a) {\n  if (b) |\n}', '{', 'if (a) {\n  if (b) {|}\n}'),
    ('a(b|)', '(', 'a(b(|))'),
    ('a|\n  b,\n);', '(', 'a(|\n  b,\n);'),
    ('a = |\n  [1],\n];', '[', 'a = [|\n  [1],\n];'),
    ('a|\nb(1);', '(', 'a(|)\nb(1);'),
    // Text.
    ('a = "b |"', '(', 'a = "b (|"'),
    ('a = "b |"', "'", "a = \"b '|\""),
    ('a = "it|"', "'", "a = \"it'|\""),
    ('a = "b |', '(', 'a = "b (|'),
    ('// b |', '(', '// b (|'),
    ('// don|', "'", "// don'|"),
    ('/* a\n\n|\n*/', '(', '/* a\n\n(|\n*/'),
    ('a = `b |`', '(', 'a = `b (|`'),
    ('a = `b\n|\n`', '(', 'a = `b\n(|\n`'),
    ('a = /b|/', '(', 'a = /b(|/'),
    ('a.b(/|)', '[', 'a.b(/[|)'),
    ('a.b(/[&|])', '"', 'a.b(/[&"|])'),
    ('a = /b/ && |', '(', 'a = /b/ && (|)'),
    (
      '/**\n * @example\n * a = |\n */',
      '(',
      '/**\n * @example\n * a = (|\n */'
    ),
    // Code after text.
    ('// a\n|', '(', '// a\n(|)'),
    ('/* a */ |', '(', '/* a */ (|)'),
    ('a = "b\n|', '(', 'a = "b\n(|)'),
    ('a = "b" + |', '(', 'a = "b" + (|)'),
    // Templates.
    (r'a = `b $|`', '{', r'a = `b ${|}`'),
    (r'a = `b $| c`', '{', r'a = `b ${|} c`'),
    (r'a = `b ${c|}`', '(', r'a = `b ${c(|)}`'),
    (r'a = `b ${|}`', '"', r'a = `b ${"|"}`'),
    (r'a = `b ${c} |`', '(', r'a = `b ${c} (|`'),
    // Closing ones that are there.
    ('log(|)', ')', 'log()|'),
    ('a[b|]', ']', 'a[b]|'),
    ('a = {|}', '}', 'a = {}|'),
    ('a = "b|"', '"', 'a = "b"|'),
    ("a = '|'", "'", "a = ''|"),
    ('a = `b|`', '`', 'a = `b`|'),
    (r'a = `b ${c|}`', '}', r'a = `b ${c}|`'),
    // Ones that are needed.
    ('log((a|)', ')', 'log((a)|)'),
    ('a[b[c|]', ']', 'a[b[c]|]'),
    (
      'a("a", () => {\n  b("b", (|)\n})',
      ')',
      'a("a", () => {\n  b("b", ()|)\n})'
    ),
    ('a = "b )|"', ')', 'a = "b ))|"'),
    (r'a = "b\|"', '"', r'a = "b\"|"'),
    ('a = "b|', '"', 'a = "b"|'),
    ('a = ""|', '"', 'a = """|'),
    ('a = don|', "'", "a = don'|"),
    // One that is right below.
    ('if (a) {\n  b();\n  |\n}', '}', 'if (a) {\n  b();\n}|'),
    ('if (a) {\n  b();\n|\n\n}\nc();', '}', 'if (a) {\n  b();\n}|\nc();'),
    ('a = [\n  1,\n  |\n];', ']', 'a = [\n  1,\n]|;'),
    (
      'if (a) {\n  if (b) {\n    c();\n  |\n}',
      '}',
      'if (a) {\n  if (b) {\n    c();\n  }|\n}'
    ),
    ('if (a) {\n  b();|\n}', '}', 'if (a) {\n  b();}|\n}'),
    // Ones that are missing over several lines.
    (
      'if (a) {\n  if (b) {\n    c();\n  |}\n',
      '}',
      'if (a) {\n  if (b) {\n    c();\n  }|}\n'
    ),
    ('a = [\n  [\n    1|];', ']', 'a = [\n  [\n    1]|];'),
    ('a(1\nlog(|)', ')', 'a(1\nlog()|'),
    ('a(\nlog(|)', ')', 'a(\nlog()|'),
    ('  a(\n  log(|)', ')', '  a(\n  log()|'),
    ('if (a) {\n  b = {|}', '}', 'if (a) {\n  b = {}|'),
    ('a = [\n  [\n    [1|]];', ']', 'a = [\n  [\n    [1]|]];'),
    ('a(\n  b(1|);', ')', 'a(\n  b(1)|);'),
    ('a(\n  b(1|)\n);', ')', 'a(\n  b(1)|\n);'),
    // One that is too many in later code.
    ('a|;\nb());', '(', 'a(|);\nb());'),
    ('a(|) => {\n  b();\n});', '(', 'a((|) => {\n  b();\n});'),
    ('a|() => {\n  b();\n});', '(', 'a(|() => {\n  b();\n});'),
    // Escapes, and regular expressions that aren't finished.
    (r'a = /\|', '(', r'a = /\(|'),
    (r'a = /\\|/', '(', r'a = /\\(|/'),
    ('a = b => /|', '(', 'a = b => /(|'),
    ('a = /[b|]', ']', 'a = /[b]|]'),
    ('if (a(b)) /|', '(', 'if (a(b)) /(|'),
    ('throw /|', '[', 'throw /[|'),
    ('(a + b) / c|', '(', '(a + b) / c(|)'),
    ('a = "?/b"; c|', '(', 'a = "?/b"; c(|)'),
    (r'a = `$| b}`;', '{', r'a = `${| b}`;'),
    ('a = `\$|\nb}`;', '{', 'a = `\${|\nb}`;'),
    (r'a = `$| {b}`;', '{', r'a = `${|} {b}`;'),
    (r'a = `$|}`;', '{', r'a = `${|}`;'),
    (r'a = `\$|`;', '{', r'a = `\${|`;'),
    (r'a = `\\$|`;', '{', r'a = `\\${|}`;'),
    ('a = "b\\\n|', '(', 'a = "b\\\n(|'),
    // Backspace.
    ('log(|)', '⌫', 'log|'),
    ('a = [|]', '⌫', 'a = |'),
    ('a = {|}', '⌫', 'a = |'),
    ('a = "|"', '⌫', 'a = |'),
    ('a = `|`', '⌫', 'a = |'),
    (r'a = `${|}`', '⌫', r'a = `$|`'),
    ('log((|)', '⌫', 'log(|'),
    ('log(a|)', '⌫', 'log(|)'),
    ('a = "(|)"', '⌫', 'a = "|)"'),
    ('a = "b"|"c"', '⌫', 'a = "b|"c"'),
    // Enter.
    ('if (a) {|}', '\n', 'if (a) {\n  |\n}'),
    ('  a = [|];', '\n', '  a = [\n    |\n  ];'),
    ('\ta(|)', '\n', '\ta(\n\t\t|\n\t)'),
    ('a(() => {|});', '\n', 'a(() => {\n  |\n});'),
    ('a = "{|}"', '\n', 'a = "{\n|}"'),
    ('if (a) {b|}', '\n', 'if (a) {b\n|}'),
  ]);
  check('typescript', [
    ('const a = (b: string|', ')', 'const a = (b: string)|'),
    ('a = |', '{', 'a = {|}'),
  ]);
  check('jsx', [
    ('a = <p className=|>b</p>;', '"', 'a = <p className="|">b</p>;'),
    ('a = <p onClick=|>b</p>;', '{', 'a = <p onClick={|}>b</p>;'),
    ('a = <p>|</p>;', '{', 'a = <p>{|}</p>;'),
    ('a = <p>b |</p>;', '(', 'a = <p>b (|</p>;'),
    ('a = <p>don|</p>;', "'", "a = <p>don'|</p>;"),
    ('a = <p>{|}</p>;', '"', 'a = <p>{"|"}</p>;'),
    ('a = <ul>|</ul>;', '\n', 'a = <ul>\n  |\n</ul>;'),
    ('a = <>|</>;', '\n', 'a = <>\n  |\n</>;'),
  ]);
  check('css', [
    ('h1 |', '{', 'h1 {|}'),
    ('h1 {|}', '\n', 'h1 {\n  |\n}'),
    ('h1 {\n  color: rgb|\n}', '(', 'h1 {\n  color: rgb(|)\n}'),
    ('h1 {\n  color: rgb|;\n}', '(', 'h1 {\n  color: rgb(|);\n}'),
    ('a|', '[', 'a[|]'),
    ('a[b=|]', '"', 'a[b="|"]'),
    ('/* a | */', '(', '/* a (| */'),
    ('h1 {|}', '⌫', 'h1 |'),
    (r'.a\| {}', '[', r'.a\[| {}'),
    ('h1 { width: calc|; }\n.a\\) {}', '(', 'h1 { width: calc(|); }\n.a\\) {}'),
    (r'.a:not(:is(.b|).c\) {}', ')', r'.a:not(:is(.b)|).c\) {}'),
    ('h1 { width: calc((|) }', '⌫', 'h1 { width: calc(| }'),
    ('h1 { color: | }', '`', 'h1 { color: `| }'),
    ('h1 |', '"', 'h1 "|"'),
    ('h1 "|"', '"', 'h1 ""|'),
    ('h1 "|"', '⌫', 'h1 |'),
  ]);
  check('html', [
    ('<p class=|>', '"', '<p class="|">'),
    ('<p class=|', '"', '<p class="|"'),
    ('<p class="a|">', '"', '<p class="a"|>'),
    ('<p class="|">', '⌫', '<p class=|>'),
    ('<p>a |</p>', '(', '<p>a (|</p>'),
    ('<p>a |</p>', '"', '<p>a "|</p>'),
    ('<p>don|</p>', "'", "<p>don'|</p>"),
    ('<p>a = |</p>', '"', '<p>a = "|</p>'),
    ('<p>(|)</p>', '⌫', '<p>|)</p>'),
    ('<p>(|)</p>', ')', '<p>()|)</p>'),
    ('|', '{', '{|'),
    ('<ul>|</ul>', '\n', '<ul>\n  |\n</ul>'),
    ('  <ul class="a">|</ul>', '\n', '  <ul class="a">\n    |\n  </ul>'),
    ('<ul>|</li>', '\n', '<ul>\n|</li>'),
    ('<br>|</p>', '\n', '<br>\n|</p>'),
    ('<p>a|</p>', '\n', '<p>a\n|</p>'),
    ('<script>\n|\n</script>', '(', '<script>\n(|)\n</script>'),
    ('<script>\na();\n\n|\n</script>', '[', '<script>\na();\n\n[|]\n</script>'),
    ('<style>\nh1 |\n</style>', '{', '<style>\nh1 {|}\n</style>'),
    ('<p onclick="a|">', '(', '<p onclick="a(|)">'),
    ('<p onclick="a()|">', '"', '<p onclick="a()"|>'),
    ('<p onclick="a()|', '"', '<p onclick="a()"|'),
    ('<p onclick="a(|)">', "'", '<p onclick="a(\'|\')">'),
    ("<p onclick='a(|)'>", '"', "<p onclick='a(\"|\")'>"),
    ('<p onclick="a(\'|\')">', "'", '<p onclick="a(\'\'|)">'),
    ('<p onclick="a(\'|\')">', '⌫', '<p onclick="a(|)">'),
    ('<p onclick="a(|)">', '"', '<p onclick="a("|)">'),
    ('<p onclick="|">', '(', '<p onclick="(|)">'),
    ('<p onclick="|">', '⌫', '<p onclick=|>'),
    ('<p onclick=a|>', '(', '<p onclick=a(|)>'),
    ('<p onclick=a(|)>', '⌫', '<p onclick=a|>'),
    ('<p style="a: \'b |\'">', '(', '<p style="a: \'b (|\'">'),
    ('<p style="a: \'b|\'">', "'", '<p style="a: \'b\'|">'),
    ('<p style="a: b; /* c | */">', '(', '<p style="a: b; /* c (| */">'),
    ('<p style="/* c */ a: b|">', '(', '<p style="/* c */ a: b(|)">'),
    ('<p onclick="return /|">', '(', '<p onclick="return /(|">'),
    ('<p oninput="a = /[b|]">', ']', '<p oninput="a = /[b]|]">'),
    ('<a href="?/b" onclick="c|">', '(', '<a href="?/b" onclick="c(|)">'),
    ('<p class= |>', '"', '<p class= "|">'),
    ('<input value=|/>', '"', '<input value="|"/>'),
    (
      '<script type="text/plain"\n>|</script>',
      '(',
      '<script type="text/plain"\n>(|</script>'
    ),
    (
      '<script\n  type="module"\n>\n|\n</script>',
      '(',
      '<script\n  type="module"\n>\n(|)\n</script>'
    ),
    ('<p style="content: |">', "'", '<p style="content: \'|\'">'),
    (
      '<script type="text/plain">\n|\n</script>',
      '(',
      '<script type="text/plain">\n(|\n</script>'
    ),
    (
      '<script type="text/plain">\na |\n</script>',
      '"',
      '<script type="text/plain">\na "|\n</script>'
    ),
    (
      '<script type="module">\n|\n</script>',
      '(',
      '<script type="module">\n(|)\n</script>'
    ),
    (
      '  <ul\n    class="a">|</ul>',
      '\n',
      '  <ul\n    class="a">\n    |\n  </ul>'
    ),
    ('<UL>|</ul>', '\n', '<UL>\n  |\n</ul>'),
    ('<p title="<">|</p>', '\n', '<p title="<">\n  |\n</p>'),
    ('<br/>|</br>', '\n', '<br/>\n|</br>'),
    ('<!-- |', '(', '<!-- (|'),
  ]);
}
