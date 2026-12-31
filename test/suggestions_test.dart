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

  /// The code with `|` where the cursor goes, or an empty string if there is
  /// nothing to go past.
  String step(String language, String code) {
    final offset = code.indexOf('|');
    final text = code.replaceFirst('|', '');
    final result = TextMateHighlighterRegistry.instance
        .highlighterFor(language)!
        .tokenize(text);
    final before = text.substring(0, offset).split('\n');
    final found = stepAt(language, result.lines, result.tokens,
        before.length - 1, before.last.length);
    if (found == null) return '';
    final to = offset + found.past;
    return text.replaceRange(to, to, '${found.text}|');
  }

  /// Each tap leads from one of [states] to the next one.
  void checkSteps(String language, List<String> states) {
    test('$language steps: ${states.first}', () {
      for (var i = 0; i + 1 < states.length; i++) {
        expect(step(language, states[i]), states[i + 1]);
      }
    });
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
    'doc|': 'ument.',
    'console.l|': 'og(^)',
    'document.q|': 'uerySelector(^)',
    'const a = [];\na.fi|': 'lter(^)',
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
    'for|': ' (^)',
    'const userName = 1;\nuserNam|': '',
  });
  check('typescript', {'const userName = 1;\nus|': 'erName'});
  check('python', {
    'user_name = 1\npr|': 'int(^)',
    'user_name = 1\nprint(us|)': 'er_name',
    'user_name = 1\nprint(f"{us|}")': 'er_name',
    'user_name = 1\nprint("us|")': '',
    'user_name = 1\n# us|': '',
    'user_name = 1\ndef us|': '',
    'names = []\nnames.ap|': 'pend(^)',
    'import random\nrandom.r|': 'andint(^)',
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
    'const userName = 1;\nconst a = <p>{us|}</p>;': 'erName',
    'const userName = 1;\nconst a = <p>{us|}': 'erName',
    'const userName = 1;\nconst a = <p>us|': '',
  });

  // The end of a tag, and the value of an attribute.
  check('html', {
    '<p|': '>^</p>',
    '<h1|': '>^</h1>',
    '<di|': 'v>^</div>',
    '<DIV|': '',
    '<div>\n  <div|\n</div>': '>^</div>',
    '<li><p|</li>': '>^</p>',
    '<br|': '>',
    '<body>\n  <hr|\n</body>': '>',
    '<b|': '',
    '<x|': '',
    // Not with its attributes or its end there.
    '<p |': '',
    '<p|>': '',
    '<p| class="a">': '',
    '<p|\n  class="a">': '',
    '<p|\n>a</p>': '',
    '<button|\n  disabled>': '',
    '<input>\n<video|\n  controls\n  loop>': '',
    '<p|\n  class\n>': '',
    '<p|\nSome text': '>^</p>',
    '<p|\n<b>a</b>': '>^</p>',
    // Not for a tag that needs an attribute.
    '<a|': '',
    '<img|': '',
    '<input|': '',
    '<inpu|': '',
    // Only the end if it is closed already.
    '<p|</p>': '>',
    '<ul|\n  <li>a</li>\n</ul>': '>',
    '<li|\n<li>a</li>': '>^</li>',
    '<div>\n  <div|\n  <div>a</div>\n</div>': '>^</div>',
    '<div>\n  <div|\n  </div>\n</div>': '>',
    '<div|\n</div\n>': '>',
    '<ul|\n<!-- </ul> -->': '>^</ul>',
    '<ul|\n<!-- <ul> -->\n</ul>': '>',
    '<ul|\n<script>\na = "</ul>";\n</script>': '>^</ul>',
    '<div|\n<div title="a > b">c</div>\n</div>': '>',
    '<div|\n<div title="</div>">c</div>': '>^</div>',
    '<ul|\n<li>don\'t</li>\n</ul>': '>',
    // Only what can be in the head.
    '<head>\n  <br|': '',
    '<head>\n  <title|': '>^</title>',
    '<head>\n<body>\n  <h1|': '>^</h1>',
    '<!-- <p|': '',
    '<p>a &lt;p|</p>': '',
    '<script>\nif (a <p|\n</script>': '',
    '<img alt|': '="^"',
    '<img alt|>': '="^"',
    '<p id|></p>': '="^"',
    '<img al|': '',
    '<img alt|=""': '',
    '<img alt|\n  = "a">': '',
    '<input required|': '',
    '<div data-|': '',
    '<input max|': '="^"',
    '<p>alt|</p>': '',
  });
  check('jsx', {
    'const a = <p|': '>^</p>',
    'const a = (\n  <div>\n    <p|\n  </div>\n);': '>^</p>',
    'const a = <div>{b && <p|}</div>': '>^</p>',
    'const a = <div><br|</div>': ' />',
    'function Card() {}\nconst a = <Card|': '',
    'if (a <p|': '',
    'const a = <button disabled={b<p|} />;': '',
    'const a = <button disabled={b<bu|} />;': '',
    'const a = <div>{b<p|}</div>;': '',
    'const a = <p|\n  {...props}\n/>;': '',
    'const a = <div|\n  <div onClick={() => b()} />\n</div>;': '>',
    'const a = <div|\n  {/* </div> */}\n  <p>b</p>': '>^</div>',
    'const a = <p onClick|\n  ={b}>': '',
    'const a = <Card title={<p|} />;': '>^</p>',
    'const a = <ul>{b.map((c) => { return <li|})}</ul>;': '>^</li>',
    'const a = <div>{b(1) <p|}</div>;': '',
    'const a = <p className|': '="^"',
    'const a = <p onClick|': '={^}',
    'const a = <input disabled|': '',
  });
  check('typescript', {'let a: Array<p|': ''});

  // What came out of trying to break it.
  check('html', {
    '<ul>\n  <li>One</l|': 'i>',
    '<ul>\n  <li>One</li|': '',
    '<ul>\n  <li|': '>^</li>',
    '<select>\n</se|': 'lect>',
    '<footer>\n<p>a</p>\n</fo|': 'oter>',
    '<table><tr><th>A</th|': '',
    '<h1 title="a > b"><!-- <b> --></|': 'h1>',
    '<DIV>|': '^</div>',
    '<BR>|': '',
    '<!-- Add <h1> here -->\n<h1>|\n</h1>': '',
    '<style>\nh1 { color: red; }\n</|': 'style>',
    '<script>\nconst a = "<b>";\n</|': 'script>',
    '<div\n  cl|': 'ass="^"',
    '<input re|': '',
    '<input req|': 'uired',
  });
  check('css', {
    'h1 { padding| }': '',
    'h1 { margi| }': '',
    'h1 { margin-| }': 'top: ',
    'h1 { flex-direction: row|; }': '',
    'h1 { display: ce|; }': '',
    'h1 { text-align: ce|; }': 'nter',
    'h1 { color: red !im|; }': 'portant',
    'h1 { color: #ba|; }': '',
    'h1 { width: 10re|; }': '',
    'h1 { background: url(im|); }': '',
    'h1 {\n  background: linear-gradient(\n    wh|\n  );\n}': 'ite',
    'h1 {\n  transition:\n    op|\n}': 'acity',
    'h1 { grid-template-columns: repeat(auto-|); }': 'fit',
  });
  check('javascript', {
    'cons|': '',
    'conso|': 'le.',
    'console.log(1);\ncons|': '',
    'document.querySelector|': '(^)',
    'fetch(url)\n  .th|': 'en(^)',
    'const a = nums\n  .fi|': 'lter(^)',
    'const num1 = 1, nu|': '',
    'function add(num1, nu|)': '',
    'const num1 = 1;\nfunction add(a = nu|)': 'm1',
    'switch (a) {\n  default:\n    obj.d|': '',
    'const userName = 1;\nconst r = /us|': '',
    'const userName = 1;\nconst r = 4 / us|': 'erName',
    'const userName = 1;\nconst { us|': '',
    'const list = [...userNames, ...us|]': 'erNames',
    'import us|': '',
  });
  check('jsx', {
    'const a = <div>\n  <Foo disabled={n > 1} />\n</|': 'div>',
    'const a = <div>\n  {/* <span> */}\n</|': 'div>',
    'const a = <div>{n < max && m > 1}</|': 'div>',
    'const a = <><h1>a</h1></|': '',
    'const a = <Link><p>a</p></|': 'Link>',
    'const a = (\n  <div>|\n    <div className="line" />\n  </div>\n);': '',
    'const a = <div cl|>': 'assName="^"',
    'const a = <button onCl|>': 'ick={^}',
    'function UserCard() {}\nconst a = <Us|': 'erCard',
  });
  check('tsx', {
    'const [a, b] = useState<string>("");\nreturn (\n<div>\n<h1>a</h1>\n</|':
        'div>',
  });
  check('typescript', {
    'const x: st|': 'ring',
    'const x: Array<st|': 'ring',
    'interface UserData {}\nlet a: Us|': 'erData',
  });
  check('python', {
    'if no|': '',
    'x = st|': 'r(^)',
    'with open("f") as|': '',
    'import ra|': 'ndom',
    'import math, ra|': 'ndom',
    'from random import ra|': 'ndint',
    'def add(num1, nu|)': '',
    'class A:\n    def go(se|)': 'lf',
    'class A:\n    def __in|': 'it__',
    'if a:\n    x = 1\nelse:\n    text.e|': 'xtend(^)',
    'numbers = 1\nfor nu|': '',
    'class A:\n    def go(self):\n        self.l|': '',
  });

  // What came out of trying to break it again.
  check('html', {
    '<!DOCTYPE html>|': '',
    '<!DOCTYPE html>\n<html>\n</html>\n</|': '',
    '<li><a hr|</li>': 'ef="^"',
    '<p>I <stro|</p>': 'ng',
    '<a hr|>text</a>': 'ef="^"',
    '<div>\n  <h1>|</div>': '^</h1>',
    '<script>doc|</script>': 'ument.',
    '<textarea ro|': 'ws="^"',
    '<head>\n  <lin|': '',
    '<head>\n  <li|': '',
  });
  check('jsx', {
    'const a = (\n  <div>\n    <bu|\n  </div>\n);': 'tton',
    'function Card() {}\nconst a = (\n  <div>\n    <Ca|\n  </div>\n);': 'rd',
    'const a = (\n  <div>\n    <input pla|\n  </div>\n);': 'ceholder="^"',
    'const a = (\n  <div>\n    <button onCl|\n  </div>\n);': 'ick={^}',
    'const a = <input ty| />': 'pe="^"',
    'const total = 1;\nconst a = () => <p>{page} / {to|}': 'tal',
  });
  check('javascript', {
    'const x = Ma|': 'th.',
    'let done = tr|': 'ue',
    'class A {\n  constr|\n}': 'uctor(^)',
    'class A {\n  a() {}\n  sta|\n}': 'tic',
    'const total = 1;\nitems.forEach(function (item) { log(item, to|': 'tal',
    'const total = 1;\nconst t = `\${page} / \${to|}`;': 'tal',
    'item.classList.add|': '(^)',
    'item.classList.to|': 'ggle(^)',
    'console.i|': 'nfo(^)',
    'const x = re|': '',
    'console.log(wh|)': '',
  });
  check('typescript', {
    'type|': '',
    'interf|': 'ace',
    'class A {\n  priv|\n}': 'ate',
  });
  check('tsx', {'const [a, b] = useState<st|>': 'ring'});
  check('python', {
    'class Dog:\n    def bark(self):\n        se|': 'lf.',
    'class Dog(Animal):\n    def __init__(self):\n        su|': 'per().',
    'total = 1\ndef f(a, b): return g(a, to|)': 'tal',
    'import json\njson.lo|': 'ads(^)',
    'import time\ntime.s|': 'leep(^)',
    'class Dog:\n    def speak(self):\n        pass\n\nd = Dog()\nd.sp|':
        'eak()',
  });

  // What always comes after a word is added to it.
  check('javascript', {
    'function greet() {}\ngr|': 'eet()',
    'function greet(name) {}\ngr|': 'eet(^)',
    'const greet = (name) => name;\ngr|': 'eet(^)',
    'const total = 1;\nto|': 'tal',
    'const name = "a";\nname.toUp|': 'perCase()',
    'const name = "a";\nname.le|': 'ngth',
    'item.cl|': 'assList.',
    'item.style.co|': 'lor',
    'Math.P|': '',
    'const a = pars|': 'eInt(^)',
    'wh|': 'ile (^)',
    'const a = new Da|': 'te(^)',
    'const a = Obj|': 'ect.',
    'class Animal {}\nconst a = new An|': 'imal()',
    // A function that is given to another one is not called.
    'function greet() {}\nsetTimeout(gr|': 'eet',
    'function greet() {}\nitem.addEventListener("click", gr|': 'eet',
    'function greet() {}\nitem.onclick = gr|': 'eet',
    'function greet() {}\nexport default gr|': 'eet',
  });
  check('jsx', {
    'function greet() {}\nconst a = <button onClick={gr|}>': 'eet',
  });
  check('python', {
    'def greet():\n    pass\ngr|': 'eet()',
    'def greet(name):\n    pass\ngr|': 'eet(^)',
    'names = []\nprint(0, le|)': 'n(^)',
    'for i in ra|': 'nge(^)',
    'import random\nra|': 'ndom.',
    'random_number = 1\nrandom_|': 'number',
    'name = "a"\nname.up|': 'per()',
    'import math\nmath.p|': '',
    'a = flo|': 'at(^)',
    'def add(a: flo|': 'at',
    'raise Val|': 'ueError(^)',
    'try:\n    pass\nexcept Val|': 'ueError',
    'class Dog:\n    pass\ndog = Do|': '',
    'class Animal:\n    pass\nclass Dog(An|': 'imal',
    'class Animal:\n    pass\ndog = An|': 'imal()',
  });

  // What a name is decides whether brackets come after it.
  // An attribute that is named like a method of a built-in type.
  check('python', {
    'class Book:\n    def __init__(self, title):\n        self.ti|': 'tle',
    'class Book:\n    def __init__(self, title):\n        self.title = title\nbook = Book("a")\nprint(book.ti|)':
        'tle',
    'class Cart:\n    def __init__(self):\n        self.items = []\n    def add(self, item):\n        self.it|':
        'ems',
    'class C:\n    def __init__(self):\n        self.count = 0\n    def up(self):\n        self.co|':
        'unt',
  });
  // A variable that is named like a method that was called.
  check('python', {
    'import random\nchoice = random.choice(["a", "b"])\nif cho|': 'ice',
    'text = "a"\ncount = text.count("a")\nprint(cou|)': 'nt',
    'names = []\nindex = names.index("a")\nprint(names[ind|])': 'ex',
    'area = shape.area()\nprint(ar|)': 'ea',
  });
  // A variable whose name is in a text or comment with a bracket.
  check('python', {
    'item = input("Enter item(s): ")\nprint(it|)': 'em',
    '# names(x)\nnames = []\nfor n in na|': 'mes',
  });
  // A variable that is named like a built-in function.
  check('python', {
    'list = [1, 2]\nfor x in li|': 'st',
    'input = input("a")\nif inp|': 'ut',
  });
  // A function that is passed on.
  check('python', {
    'def say_hi():\n    print("hi")\nb = Button(root, command=say|)': '_hi',
    'def work():\n    pass\nt = Thread(target=wo|)': 'rk',
    'counts = {}\nbest = max(counts, key=counts.g|)': 'et',
    'x = sorted(names, key=str.lo|)': 'wer',
    'x = list(map(str.st|))': 'rip',
    'd = field(default_factory=li|)': 'st',
    'p.add_argument("--n", type=flo|)': 'at',
  });
  // A property.
  check('python', {
    'class C:\n    @property\n    def area(self):\n        return 1\nc = C()\nprint(c.ar|)':
        'ea',
  });
  // A class that is used as a type.
  check('python', {
    'class Animal:\n    pass\ndef feed(a: Ani|': 'mal',
    'class Animal:\n    pass\ndef make() -> Ani|': 'mal',
    'class Animal:\n    pass\na: list[Ani|': 'mal',
    'class Animal:\n    pass\nisinstance(x, (Ani|))': 'mal',
    'if type(x) == flo|': 'at',
    'class Animal:\n    pass\nif type(x) is Ani|': 'mal',
  });
  // Missing brackets.
  check('python', {
    'age = input()\nprint(flo|)': 'at(^)',
    'x = {"a": li|}': 'st(^)',
    'def get_area(r):\n    return r\nprint("Area:", get|)': '_area(^)',
    'from random import randint\nx = rand|': 'int(^)',
    'from math import sqrt\nx = sq|': 'rt(^)',
    'double = lambda x: x * 2\ny = dou|': 'ble(^)',
  });
  // Missing dot.
  check('python', {
    'import random, math\nx = rand|': 'om.',
    'import datetime\nx = dat|': 'etime.',
  });
  // Nothing goes in the brackets.
  check('python', {
    'class Dog:\n    def bark(self):\n        pass\nd = Dog()\nd.ba|': 'rk()',
    'class Doggy:\n    pass\nd = Dog|': 'gy()',
  });

  test('a very long line does not slow it down', () {
    final code = '${'a(b,c);' * 12000}\nzq';
    final result = TextMateHighlighterRegistry.instance
        .highlighterFor('javascript')!
        .tokenize(code);
    final clock = Stopwatch()..start();
    for (var i = 0; i < 5; i++) {
      suggestAt('javascript', result.lines, result.tokens, 1, 2);
    }
    // It takes some milliseconds. Looking up every name took over a second.
    expect(clock.elapsedMilliseconds, lessThan(1000));
  });

  // A variable hides the function with its name.
  check('python', {
    'def average(nums):\n    average = sum(nums)\n    return aver|': 'age',
    'def name():\n    pass\ndef greet(name):\n    print(na|)': 'me',
    'def letter(x):\n    pass\nfor letter in "abc":\n    print(lett|)': 'er',
    'class A:\n    def total(self):\n        pass\n'
        'class B:\n    def b(self):\n        self.total = 1\n'
        '        print(self.tot|)': 'al',
    // Not outside of that function.
    'def total(a):\n    total = 1\n    return total\nprint(tot|)': 'al(^)',
  });

  // A variable hides the function with its name.
  check('javascript', {
    'function total(a) {\n  let total = 0;\n  return tot|\n}': 'al',
    'function total(a) {\n  return 1;\n}\ntot|': 'al(^)',
  });

  // A function that is passed on.
  check('python', {
    'def say_hi(a):\n    pass\nx = sorted(d.items(), key=say|)': '_hi',
    'def say_hi(a):\n    pass\nb = Button(\n    root,\n    command=say|\n)':
        '_hi',
    'def say_hi(a):\n    pass\nroot.after(1000, say|)': '_hi',
    'def say_hi(a):\n    pass\nx = say|': '_hi(^)',
    'print("All except", str|)': '(^)',
  });

  // Classes.
  check('python', {
    'from enum import Enum\nclass Color(Enum):\n    RED = 1\nc = Col|': 'or.',
    'class Config:\n    SIZE = 1\nprint(Conf|)': 'ig.',
    '@dataclass\nclass Point:\n    x: int\np = Poi|': 'nt(^)',
    'class Board:\n    def __init__(\n        self,\n        width,\n    ):\n'
        '        pass\nb = Boa|': 'rd(^)',
    'class Book:\n    title = "x"\nbook = Book()\nprint(book.ti|)': 'tle',
    'if type(x) in (int, flo|)': 'at',
  });

  // Only values that fit the property.
  check('css', {
    'h1 { align-items: space-|': '',
    'h1 { align-self: space-|': '',
    'h1 { align-items: flex-st|': 'art',
    'h1 { justify-content: space-b|': 'etween',
    'h1 { align-content: space-a|': 'round',
    'h1 { color: linear-|': '',
    'h1 { background-color: linear-|': '',
    'h1 { border-color: linear-|': '',
    'h1 { background: linear-|': 'gradient',
    'h1 { max-width: au|': '',
    'h1 { max-width: fit-|': 'content',
    'h1 { min-width: au|': 'to',
    'h1 { width: au|': 'to',
  });

  // Out of brackets, quotes and tags, one at a time.
  checkSteps('javascript', [
    'console.log("Hi|");',
    'console.log("Hi"|);',
    'console.log("Hi");|',
  ]);
  checkSteps('javascript', ['foo(bar(1|))', 'foo(bar(1)|)', 'foo(bar(1))|']);
  checkSteps('javascript', ['const a = [1, 2|];', 'const a = [1, 2];|']);
  checkSteps('javascript', ['const a = { b: 1| };', 'const a = { b: 1 };|']);
  checkSteps('javascript', [
    r'foo(`a ${b|}`)',
    r'foo(`a ${b}|`)',
    r'foo(`a ${b}`|)',
    r'foo(`a ${b}`)|',
  ]);
  checkSteps(
      'javascript', ["const a = 'b|';", "const a = 'b'|;", "const a = 'b';|"]);
  checkSteps('python', ['print("Hi|")', 'print("Hi"|)', 'print("Hi")|']);
  checkSteps('python', ['a = f"b{c|}"', 'a = f"b{c}|"', 'a = f"b{c}"|']);
  checkSteps('python', ['a = """b|"""', 'a = """b"""|']);
  checkSteps('python', ['def a(b|):', 'def a(b):|']);
  checkSteps('css',
      ['a { b: calc(1px|); }', 'a { b: calc(1px);| }', 'a { b: calc(1px); }|']);
  checkSteps('css', ['a[b="c|"]', 'a[b="c"|]', 'a[b="c"]|']);
  checkSteps('html', [
    '<p class="a|"></p>',
    '<p class="a"|></p>',
    '<p class="a">|</p>',
  ]);
  checkSteps('html', [
    '<li><a href="b">c|</a></li>',
    '<li><a href="b">c</a>|</li>',
    '<li><a href="b">c</a></li>|',
  ]);
  checkSteps(
      'html', ['<img src="a|" />', '<img src="a"| />', '<img src="a" />|']);
  checkSteps('jsx', ['a = <p>{b|}</p>', 'a = <p>{b}|</p>', 'a = <p>{b}</p>|']);

  // To the end of a block, if the next row only closes it.
  checkSteps('javascript', [
    'a(() => {\n  b(1|);\n});',
    'a(() => {\n  b(1);|\n});',
    'a(() => {\n  b(1);\n});|',
  ]);
  checkSteps('javascript', ['a = [\n  1,\n  2|\n];', 'a = [\n  1,\n  2\n];|']);
  checkSteps('html', [
    '<ul>\n  <li>a|</li>\n</ul>',
    '<ul>\n  <li>a</li>|\n</ul>',
    '<ul>\n  <li>a</li>\n</ul>|',
  ]);
  // Rows and blocks that end in several ways.
  checkSteps('css', ['a { b: red|; }', 'a { b: red;| }', 'a { b: red; }|']);
  checkSteps('css', ['a { b: calc(50%|); }', 'a { b: calc(50%);| }']);
  checkSteps('javascript', [
    'a.forEach((b) => { log(b|); });',
    'a.forEach((b) => { log(b);| });',
    'a.forEach((b) => { log(b); }|);',
    'a.forEach((b) => { log(b); });|',
  ]);
  checkSteps(
      'html', ['<script>\na();|\n</script>', '<script>\na();\n</script>|']);
  checkSteps('html', [
    '<style>\na { b: red; }|\n</style>',
    '<style>\na { b: red; }\n</style>|',
  ]);
  checkSteps('html', ['<script>|\n</script>', '']);
  checkSteps('python', ['a = {\n  "b": 1|\n}', 'a = {\n  "b": 1\n}|']);
  checkSteps('javascript', ['a = {\n  b: c|\n};', 'a = {\n  b: c\n};|']);
  checkSteps('javascript', ['if (a) {\n  b|\n}', '']);
  checkSteps('javascript', ['a = /b|/;', 'a = /b/|;']);
  checkSteps('javascript', ['a.test(/b|/gi);', 'a.test(/b/gi|);']);
  checkSteps('typescript', ['type A = B<C|>;', 'type A = B<C>;|']);

  // A value has to follow.
  checkSteps('javascript', ['log(5 /|);', '']);
  checkSteps('javascript', ['log(5 %|);', '']);
  checkSteps('python', ['print(5 //|)', '']);
  checkSteps('css', ['a { b: calc(10px /|); }', '']);
  // `}}` is one character in the text of an f-string.
  checkSteps('python', ['f"{{a|}}"', '']);
  checkSteps('python', ['f"{{{a|}}}"', 'f"{{{a}|}}"']);

  checkSteps('css', ['a {\n  b: red;|\n}', 'a {\n  b: red;\n}|']);

  // The `;` after a value.
  checkSteps('css', [
    'a {\n  color: rgb(0, 0, 0|)\n}',
    'a {\n  color: rgb(0, 0, 0)|\n}',
    'a {\n  color: rgb(0, 0, 0);|\n}',
    'a {\n  color: rgb(0, 0, 0);\n}|',
  ]);
  for (final value in [
    'color: red', 'color: MidnightBlue', 'color: #fff', 'color: #a1b2c3', //
    'color: var(--b)', 'color: red !important', 'width: 10px', 'width: 50%',
    'width: calc(100% - (1px + 2px))', 'margin: 0', 'margin: 0 auto',
    'content: "("', "font-family: 'Lato', sans-serif", 'opacity: 0.5',
    'z-index: -1', 'font-weight: 700', 'aspect-ratio: 16 / 9', '--b: 10px',
    'border: none', 'border: 0', 'border: 1px solid red',
    'border: 1px solid var(--b)', 'border-radius: 5px', 'border-width: 1px',
    'box-shadow: 0 0 5px rgba(0, 0, 0, 0.5)', 'transition: all 0.3s ease',
    'transition: none', 'grid-template-columns: repeat(2, 1fr)',
    'background-repeat: repeat', 'transition:\n    color 1s,\n    top 2s',
    'color: red !IMPORTANT', 'transition: top 1S', 'grid-row-end: 2',
    'columns: 2', 'width: 0.0', 'opacity: 1e-1', r'content: "a\"("',
    'content: "a;b"', 'background: url("data:image/svg+xml;utf8,<svg></svg>")',
    'background: url(data:image/png;base64)', 'color: /* a; } */ red',
    'width: calc((100% - 2px) / 2)', 'grid-template-columns: [a] 1fr [b]',
    '-webkit-line-clamp: 2', 'border-inline: 1px solid red',
    'border: 1px solid red !important', 'transition: revert',
    'font: 16px Arial', 'font: italic 16px/1.5 "Open Sans", serif',
    'font: small serif', 'font: inherit', 'font: 16px/var(--a) var(--b)',
    'zoom: 1.5', 'counter-reset: a 2', 'border-image-slice: 10',
    'font-display:optional', 'width: 0 !important', 'color:red!important',
  ]) {
    test('css ends: $value', () {
      for (final after in ['', '\n}', '\n\n  color: red;\n}', '\n}\nb {\n}']) {
        expect(step('css', 'a {\n  $value|$after'), 'a {\n  $value;|$after');
      }
      expect(step('html', '<style>\na {\n  $value|\n}\n</style>'),
          '<style>\na {\n  $value;|\n}\n</style>');
    });
  }
  checkSteps('css', [
    'a {\n  color: red|\n  /* b */\n  top: 0;\n}',
    'a {\n  color: red;|\n  /* b */\n  top: 0;\n}',
  ]);
  checkSteps('css', ['a { /* b */ top: 0|\n}', 'a { /* b */ top: 0;|\n}']);
  checkSteps('css',
      ['a {\n  top: 0|\nb { top: 0; }', 'a {\n  top: 0;|\nb { top: 0; }']);
  checkSteps('html', [
    '<STYLE>\na {\n  top: 0|\n</STYLE>',
    '<STYLE>\na {\n  top: 0;|\n</STYLE>',
  ]);
  for (final value in [
    'width: 10', 'width: 10p', 'color: #ff', 'color: re', 'color:', //
    'color: ', 'color: red ', 'color: rgb(0, 0, 0', 'width: calc(1px + 2px',
    'opacity: 0.', 'font-weight: 7', 'content: "a', 'color: red;',
    'font-family: Arial,', 'color: red !', 'border: 1px', 'border: 1px solid',
    'border: 1px solid #f', 'box-shadow: 0', 'box-shadow: 0 0 5px red, 0 0 5px',
    'transition: color', 'animation: a 0', 'font: 16px', 'color: my-red',
    'grid-template-columns: repeat', 'transition: color 1s, opacity',
    'grid-template-columns: [start', '--a: [red', 'font: 16PX', 'columns: 1.',
    r'content: var(--a, "a\")"', 'grid-template-columns: REPEAT',
    'font: 16px !important', 'border: 1px solid !important', '!important',
    'color: !important', 'border-inline: 1px solid', 'opacity: 1.2.3',
    'border: /* red */ 1px solid', 'transition: top /* 1s */ ease',
    'font: small', 'font: bold', 'font: 16px/normal', 'font: 16px/var(--a)',
    'font: calc(16px + 1vw)', 'font: small !important', 'width: 10 !important',
    'width: 10p !important', 'color: #ff !important', 'color: re !important',
    'width: calc(1px]', '--a: [red)',
    // The row above misses its `;`.
    'opacity: 1\n  width: 10', 'color: red\n  font: 16px',
    'color: red\n  border: 1px solid',
  ]) {
    test('css goes on: $value', () {
      expect(step('css', 'a {\n  $value|\n  color: red;\n}'), '');
    });
  }
  for (final (language, code) in [
    ('css', 'a {\n  margin: 0|\n    auto;\n}'),
    ('css', 'a {\n  color: red|\n  ;\n}'),
    ('css', 'a {\n  color: red|\n  /* b */ ;\n}'),
    ('css', 'a {\n  margin: 0|\n  /* b */ auto;\n}'),
    ('css', 'a {\n  margin: 0|\n  /* b\n  c */\n  auto;\n}'),
    ('css', 'form {\n  input:disabled|\n  {\n    color: red;\n  }\n}'),
    ('css', 'form {\n  input:disabled|\n}'),
    ('css', 'a {\n  color: red| blue;\n}'),
    ('css', 'a:hover|\n{\n}'),
    ('css', 'ul {\n  li:nth-child(2)|\n  {\n  }\n}'),
    ('css', '@media (max-width: 10px)|\n{\n}'),
    ('css', '/* a { color: red|\n*/'),
    ('html', '<p style="color: red|'),
    ('html', '<p>color: red|\n</p>'),
    ('javascript', 'a = {\n  color: "red"|\n'),
  ]) {
    test('$language does not end: $code',
        () => expect(step(language, code), ''));
  }

  for (final (language, code) in [
    // Nothing is in it yet.
    ('javascript', 'foo(|)'),
    ('javascript', 'foo("|")'),
    ('javascript', 'const a = {|};'),
    ('html', '<p>|</p>'),
    ('html', '<p class="|"></p>'),
    ('html', '<ul>|\n</ul>'),
    // More has to come.
    ('javascript', 'foo(1, |)'),
    ('javascript', 'foo(1,|)'),
    ('javascript', 'foo(a +|)'),
    ('javascript', 'foo(a.|)'),
    ('javascript', 'foo(new|)'),
    ('javascript', 'foo(a |)'),
    ('python', 'print(a and|)'),
    ('html', '<p |></p>'),
    ('html', '<p class=|></p>'),
    ('javascript', 'a = {\n  b: 1,|\n}'),
    ('javascript', '{\n  a = b|\n}'),
    ('javascript', '{\n  if (a)|\n}'),
    // It isn't code, or doesn't close anything.
    ('html', '<p>a (b|) c</p>'),
    ('html', '<p>(b|)</p>'),
    ('javascript', '// foo(1|)'),
    ('javascript', 'foo("a (b|) c")'),
    ('javascript', 'foo(1|, 2)'),
    ('javascript', 'foo(1|) + 2'),
    ('javascript', '{\n  a();|\n\n  b();\n}'),
    ('javascript', '{\n  a();|\n} else {'),
    ('javascript', '|)'),
    ('javascript', 'foo|'),
  ]) {
    test('$language nothing to go past: $code',
        () => expect(step(language, code), ''));
  }
}
