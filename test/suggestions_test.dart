import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/editor/suggestions.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => TextMateHighlighterRegistry.instance.initialize());

  /// The code with the suggestion in `[]` where the `|` is, and `^` where the
  /// cursor goes if that is not at its end.
  String suggest(String language, String code) {
    final offset = code.indexOf('|');
    final text = code.replaceFirst('|', '');
    final result = TextMateHighlighterRegistry.instance
        .highlighterFor(language)!
        .tokenize(text);
    final before = text.substring(0, offset).split('\n');
    final found = suggestAt(language, result.lines, result.tokens,
        before.length - 1, before.last.length);
    if (found == null) return '';
    return found.caret == found.text.length
        ? found.text
        : found.text.replaceRange(found.caret, found.caret, '^');
  }

  void check(String language, Map<String, String> cases) {
    for (final MapEntry(:key, :value) in cases.entries) {
      test('$language: $key', () => expect(suggest(language, key), value));
    }
  }

  check('javascript', {
    'const userName = 1;\nus|': 'erName',
    'const userName = 1;\nconst userList = 2;\nus|': 'erList',
    'us|\nconst userName = 1;': 'erName',
    'const userName = 1;\nalert(us|);': 'erName',
    'doc|': 'ument',
    'console.l|': 'og',
    'document.q|': 'uerySelector',
    'const a = [];\na.fi|': 'lter',
    'const user = { nickname: 1 };\nuser.ni|': 'ckname',
    'const total = 1;\nconst text = `\${to|}`;': 'tal',
    // Nothing to suggest.
    'u|': '',
    'const userName = 1;\n// us|': '',
    'const userName = 1;\nconst a = "us|";': '',
    '// userName\nus|': '',
    'const userName = 1;\nconst us|': '',
    'const userName = 1;\nus| = 2;': '',
    'const userName = 1;\nus|er': '',
    'for|': '',
    'const userName = 1;\nuserNam|': '',
  });
  check('typescript', {'const userName = 1;\nus|': 'erName'});
  check('python', {
    'user_name = 1\npr|': 'int',
    'user_name = 1\nprint(us|)': 'er_name',
    'user_name = 1\nprint(f"{us|}")': 'er_name',
    'user_name = 1\nprint("us|")': '',
    'user_name = 1\n# us|': '',
    'user_name = 1\ndef us|': '',
    'names = []\nnames.ap|': 'pend',
    'import random\nrandom.r|': 'andint',
  });
  check('css', {
    'h1 {\n  back|\n}': 'ground-color: ',
    'h1 {\n  jus|': 'tify-content: ',
    'h1 { display: fl| }': 'ex',
    'h1 {\n  justify-content: sp|;\n}': 'ace-between',
    ':root { --main-color: red; }\nh1 { color: var(--ma|); }': 'in-color',
    'h1 {\n  /* back| */\n}': '',
    'back|': '',
  });
  check('html', {
    '<bu|': 'tton',
    '<sec|>': 'tion',
    '<img sr|': '',
    '<img pla|>': 'ceholder="^"',
    '<ul>\n  <li>One</|': 'li>',
    '<ul>\n  <li>One</li>\n</|': 'ul>',
    '<h2>|': '^</h2>',
    '<h2>|</h2>': '',
    '<p>Text</p>|': '',
    '<br>|': '',
    '<p>but|</p>': '',
    '<!-- <bu| -->': '',
    '<style>\nh1 {\n  back|\n}\n</style>': 'ground-color: ',
    '<script>\nconst userName = 1;\nus|\n</script>': 'erName',
    '<script>\nconst userName = 1;\nalert(`\${us|}`);\n</script>': 'erName',
    '<script>\nconst userName = 1;\nalert(`us|`);\n</script>': '',
  });
  check('jsx', {
    'const a = <bu|': 'tton',
    'const a = <div>\n  <h2>One</|': 'h2>',
    'const userName = 1;\nconst a = <p>{us|}</p>;': '',
    'const userName = 1;\nconst a = <p>{us|}': 'erName',
    'const userName = 1;\nconst a = <p>us|': '',
  });
}
