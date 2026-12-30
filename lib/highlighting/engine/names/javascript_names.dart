/// Works out what each name in JavaScript, TypeScript, JSX and TSX stands for,
/// also in the scripts of an HTML page, so that `ok` in `if (ok)` is colored as
/// a constant because it was declared with `const`. A TextMate grammar can't do
/// that: it only sees one line at a time. (VS Code asks TypeScript for it.)
///
/// [javaScriptNames] starts from the tokens of the grammar, which already tell
/// code from text, comments, types and tags. It goes through them once to find
/// out where every scope starts and ends and what is declared in it, and then
/// looks up every name that is used. What it can tell apart:
///
///  * what the file declares: `const`, `let` and `var`, functions, parameters,
///    classes, enums, interfaces, type aliases, also through destructuring;
///  * variables and parameters that hold a function or a class;
///  * members of the file's own classes, objects, enums and interfaces, through
///    `this`, the class, or a variable known to hold one;
///  * the global names of JavaScript and the browser, using the list in
///    `javascript_library.dart`, and what React's hooks return.
///
/// The rules are those of VS Code, also where they look odd: in `{ count }`,
/// `count` is a property and not the constant it gets its value from.
///
/// A name that is imported or that isn't declared anywhere keeps the color the
/// grammar gives it.
///
/// Code that is still being typed is the normal case, so nothing here ever
/// fails: what can't be read is skipped, and the rest still gets its answers.
library;

import '../tokenizer.dart';
import 'javascript_library.dart';
import 'name_kind.dart';

/// The names on each of [lines], given its tokens. Lines without JavaScript get
/// an empty list. Set [isTypeScript] for TypeScript and TSX, which have
/// somewhat different rules.
List<LineNames> javaScriptNames(
    List<String> lines, List<List<Token>> tokensByLine,
    {bool isTypeScript = false}) {
  final code = [
    for (var i = 0; i < lines.length; i++)
      _codeOfLine[tokensByLine[i]] ??= _readLine(lines[i], tokensByLine[i]),
  ];
  return _Analyzer(code, isJavaScript: !isTypeScript).run();
}

/// What the analyzer needs of a line. Kept for as long as the tokens are, so
/// that an edit only has to read the lines it changed.
final _codeOfLine = Expando<_Code>();

class _Code {
  final types = <int>[];
  final starts = <int>[];
  final texts = <String>[];

  void add(int type, int start, String text) {
    types.add(type);
    starts.add(start);
    texts.add(text);
  }
}

// The types of tokens.
const _name = 0;
const _typeName = 1;
const _member = 2; // the name of a member where a class or type declares it
const _literal = 3;
const _word = 4; // a keyword
const _open = 5; // ( [ < and { with what it stands for, see below
const _close = 6;
const _operator = 7;
const _tag = 8; // the parts of a JSX tag
const _reset = 9; // the end of a script
const _skip = 10;
const _mixed = 11; // read it character by character

// The braces: a block or a body, an object or a pattern, and a hole in a
// template or in JSX.
const _block = '{';
const _object = '{o';
const _hole = r'{$';

/// The type of a token by its innermost scope.
final _typeOfScope = <String, int>{};

int _classify(String scope) {
  bool has(String prefix) => scope.startsWith(prefix);
  if (scope.contains('comment') || scope.contains('.jsdoc')) return _skip;
  if (has('punctuation.definition.template-expression')) return _mixed;
  if (has('string') ||
      has('punctuation.definition.string') ||
      has('constant') ||
      scope.contains('regexp')) {
    return _literal;
  }
  if (has('meta.jsx.children')) return _skip;
  if (has('punctuation.definition.tag') ||
      has('punctuation.separator.namespace') ||
      has('entity.name.tag') ||
      has('entity.other.attribute-name') ||
      has('support.class.component')) {
    return _tag;
  }
  if (has('keyword') || has('storage') || has('variable.language')) {
    return _word;
  }
  if (has('entity.name.type') ||
      has('entity.other.inherited-class') ||
      has('support.type.primitive') ||
      has('support.type.builtin')) {
    return _typeName;
  }
  if (has('variable.object.property') || has('variable.other.enummember')) {
    return _member;
  }
  if (has('variable') ||
      has('entity.name.function') ||
      has('support') ||
      has('meta.object-literal.key')) {
    return _name;
  }
  return _mixed;
}

final _identifier = RegExp(r'^[\p{L}\p{Nl}$_#][\p{L}\p{N}\p{M}$_]*$', unicode: true);

_Code _readLine(String line, List<Token> tokens) {
  final code = _Code();
  for (final token in tokens) {
    if (token.scopes.isEmpty) continue;
    final scope = token.scopes.last;
    if (scope.endsWith('.html') ||
        scope.endsWith('.derivative') ||
        scope.endsWith('.css')) {
      if (code.types.isEmpty || code.types.last != _reset) {
        code.add(_reset, token.start, '');
      }
      continue;
    }
    final type = _typeOfScope[scope] ??= _classify(scope);
    if (type == _skip) continue;
    var start = token.start;
    var end = token.end;
    while (start < end && line.codeUnitAt(start) <= 32) {
      start++;
    }
    while (start < end && line.codeUnitAt(end - 1) <= 32) {
      end--;
    }
    if (start == end) continue;
    final text = line.substring(start, end);
    if (type == _literal) {
      if (code.types.isEmpty || code.types.last != _literal) {
        code.add(_literal, start, text);
      } else if (code.texts.last.length < 40) {
        code.texts.last += text;
      }
      continue;
    }
    if (type != _mixed && _identifier.hasMatch(text)) {
      code.add(type, start, text);
      continue;
    }
    if (type == _tag) {
      code.add(_tag, start, text);
      continue;
    }
    _readOperators(code, text, start, scope, token.scopes);
  }
  return code;
}

void _readOperators(_Code code, String text, int start, String scope,
    List<String> scopes) {
  if (scope.startsWith('punctuation.definition.typeparameters')) {
    for (var i = 0; i < text.length; i++) {
      if (text[i] == '<') code.add(_open, start + i, '<');
      if (text[i] == '>') code.add(_close, start + i, '>');
    }
    return;
  }
  var i = 0;
  while (i < text.length) {
    final char = text[i];
    switch (char) {
      case '(' || '[':
        code.add(_open, start + i, char);
      case '{' || r'$' when char == '{' || text.startsWith(r'${', i):
        if (char != '{') i++;
        code.add(_open, start + i, _braceKind(scope, scopes));
      case ')' || ']' || '}':
        code.add(_close, start + i, char);
      case ',' || ';' || ':':
        code.add(_operator, start + i,
            char == ':' && _startsType(scope) ? '::' : char);
      default:
        if (char.codeUnitAt(0) > 32) {
          final from = i;
          while (i + 1 < text.length &&
              text.codeUnitAt(i + 1) > 32 &&
              !_separators.contains(text[i + 1])) {
            i++;
          }
          final operator = text.substring(from, i + 1);
          // Words here are what the grammar couldn't make sense of.
          if (!_identifier.hasMatch(operator)) {
            code.add(_operator, start + from, operator);
          }
        }
    }
    i++;
  }
}

/// Whether the colon with this scope is one before a type, or one the grammar
/// can't place, which it often is after parameters on several lines.
bool _startsType(String scope) =>
    scope.contains('type.annotation') || scope.startsWith('meta');

const _separators = {'(', ')', '[', ']', '{', '}', ',', ';', ':'};

String _braceKind(String scope, List<String> scopes) {
  if (scope.startsWith('punctuation.definition.template-expression') ||
      scope.startsWith('punctuation.section.embedded')) {
    return _hole;
  }
  if (scope.startsWith('punctuation.definition.binding-pattern') ||
      scopes.length > 1 &&
          scopes[scopes.length - 2].startsWith('meta.objectliteral')) {
    return _object;
  }
  return _block;
}

class _Scope {
  _Scope(this.parent, {this.isFunction = false, this.self});

  final _Scope? parent;
  final bool isFunction;

  /// What `this` is here, if this scope says so.
  final _Shape? self;
  final names = <String, _Binding>{};

  void declare(String name, _Binding binding) {
    names.putIfAbsent(name, () => binding);
  }

  _Scope get ofFunction {
    var scope = this;
    while (!scope.isFunction && scope.parent != null) {
      scope = scope.parent!;
    }
    return scope;
  }

  _Binding? find(String name) {
    for (_Scope? scope = this; scope != null; scope = scope.parent) {
      final binding = scope.names[name];
      if (binding != null) return binding;
    }
    return null;
  }

  /// The function that `this` belongs to here, if it isn't in a class.
  _Binding? function;

  _Shape? get thisShape {
    for (_Scope? scope = this; scope != null; scope = scope.parent) {
      if (scope.self != null) return scope.self;
    }
    return null;
  }
}

/// A declared name or member, and where to find out more about its value.
class _Binding {
  _Binding(this.kind, {this.scope, this.value, this.type, this.path});

  final NameKind kind;
  final _Scope? scope;

  /// The first token of the value it starts with.
  final int? value;

  /// The first token of its type annotation.
  final int? type;

  /// How to get from there to this name, when it is destructured: the name of
  /// a member or the index in a list for each step. A null step is unknown.
  final List<Object?>? path;

  /// The members of a class, enum, interface or type alias itself, and of what
  /// it describes.
  _Shape? statics;
  _Shape? instance;

  /// Whether the code gives it members of its own, as in `Page.title = 'Hi'`,
  /// or members for `this`, which makes a function a class.
  bool hasMembers = false;
  bool isConstructor = false;

  _Value? _known;
  bool _busy = false;
}

/// What is known about a value.
class _Value {
  const _Value({this.isFunction = false, this.isClass = false, this.shape});

  static const unknown = _Value();
  static const function = _Value(isFunction: true);

  final bool isFunction;
  final bool isClass;
  final _Shape? shape;
}

enum _ShapeKind { object, instance, statics, type, members }

/// The members of an object, class, enum, interface or type.
class _Shape {
  _Shape(this.kind, this.open, this.scope);

  final _ShapeKind kind;

  /// The token of its opening brace.
  final int open;
  final _Scope scope;

  /// The name of the class that this one extends.
  int? parent;

  /// What the code assigns to `this`.
  final assigned = <String, _Binding>{};
  Map<String, _Binding>? _members;
}

class _Reference {
  _Reference(this.token, this.scope, {this.binding, this.isKey = false});

  final int token;
  final _Scope scope;

  /// Set where the name is declared.
  final _Binding? binding;

  /// Whether this is the name of a property: `{ name }` or `{ name: value }`.
  final bool isKey;
}

const _modifiers = {
  'abstract', 'accessor', 'async', 'declare', 'export', 'get', 'override', //
  'private', 'protected', 'public', 'readonly', 'set', 'static',
};

/// Words with more of the same expression after them.
const _continuing = {
  'as', 'extends', 'in', 'instanceof', 'is', 'keyof', 'new', 'of', //
  'satisfies', 'typeof',
};

final Map<String, NameKind> _globals = {
  for (final MapEntry(key: kind, value: names) in javaScriptGlobals.entries)
    for (final name in names.split(' ')) name: NameKind.values.byName(kind),
  'React': NameKind.module,
};

/// What React's hooks return: a function, or a list with one at an index.
const _hooks = {
  'useCallback': null,
  'useEffectEvent': null,
  'useActionState': 1,
  'useOptimistic': 1,
  'useReducer': 1,
  'useState': 1,
  'useTransition': 1,
};

/// What well-known modules are, where they are imported as a whole.
final Map<String, NameKind> _modules = {
  for (final name in const [
    'child_process', 'crypto', 'dns', 'fs', 'fs/promises', 'http', 'https', //
    'net', 'os', 'path', 'querystring', 'react', 'react-dom', 'readline',
    'url', 'util', 'zlib',
  ])
    name: NameKind.module,
  'assert': NameKind.function,
};

/// What every React component made with a class has.
final _component = {
  'props': _Binding(NameKind.constant),
  'context': _Binding(NameKind.variable),
  'state': _Binding(NameKind.variable),
  'forceUpdate': _Binding(NameKind.function),
  'setState': _Binding(NameKind.function),
};

class _Analyzer {
  _Analyzer(this.lines, {required this.isJavaScript}) {
    for (var line = 0; line < lines.length; line++) {
      final code = lines[line];
      for (var i = 0; i < code.types.length; i++) {
        if (i == 0) lineStarts.add(types.length);
        types.add(code.types[i]);
        texts.add(code.texts[i]);
        starts.add(code.starts[i]);
        lineOf.add(line);
      }
    }
    count = types.length;
  }

  final List<_Code> lines;

  /// Whether this is JavaScript, where functions can be classes and
  /// `require` is an import.
  final bool isJavaScript;

  final types = <int>[];
  final texts = <String>[];
  final starts = <int>[];
  final lineOf = <int>[];
  final lineStarts = <int>{};
  late final int count;

  /// For an opening bracket, the token that closes it, or [count]. For a
  /// closing one, the token that opens it, or -1.
  late final List<int> match;

  /// The innermost bracket around each token, or -1.
  late final List<int> around;

  late final List<_Scope?> scopeOf = List.filled(count, null);
  final global = _Scope(null, isFunction: true);

  /// The scopes that start at a token that is still to come, with their ends.
  final _coming = <int, List<(_Scope, int)>>{};

  /// Tokens that need no more looking at.
  final _handled = <int>{};
  final _references = <_Reference>[];

  /// The braces of `<a {...b}>`, and those in them. VS Code leaves the names
  /// there to the grammar.
  final _spreads = <int>{};

  /// The bodies of classes and types, and the shapes for `this` in classes.
  final _bodies = <int>{};
  final _classes = <int, (_Shape statics, _Shape instance)>{};

  List<LineNames> run() {
    final result = List<LineNames>.filled(lines.length, const []);
    if (count == 0) return result;
    _matchBrackets();
    for (var i = 1; i < count; i++) {
      if (types[i] == _open && _isSpread(i)) _spreads.add(i);
    }
    _findScopes();
    for (final i in _owners) {
      scopeOf[i]!.find(texts[i])?.hasMembers = true;
    }
    for (final i in _prototypes) {
      scopeOf[i]!.find(texts[i])?.isConstructor = true;
    }
    _references.sort((a, b) => a.token.compareTo(b.token));
    for (final reference in _references) {
      if (_spreads.contains(around[reference.token])) continue;
      final kind = _kindOf(reference);
      if (kind == NameKind.unknown) continue;
      final token = reference.token;
      final line = lineOf[token];
      if (result[line].isEmpty) result[line] = [];
      result[line]
        ..add(starts[token])
        ..add(starts[token] + texts[token].length)
        ..add(kind.index);
    }
    return result;
  }

  void _matchBrackets() {
    match = List.filled(count, -1);
    around = List.filled(count, -1);
    final open = <int>[];
    for (var i = 0; i < count; i++) {
      around[i] = open.isEmpty ? -1 : open.last;
      final type = types[i];
      if (type == _open) {
        match[i] = count;
        open.add(i);
      } else if (type == _close) {
        final wanted = switch (texts[i]) {
          ')' => '(',
          ']' => '[',
          '>' => '<',
          _ => '{',
        };
        final at = open.lastIndexWhere((o) => texts[o].startsWith(wanted));
        if (at < 0) continue;
        // A bracket that was never closed ends where the one around it does.
        for (var k = at; k < open.length; k++) {
          match[open[k]] = i;
        }
        match[i] = open[at];
        around[i] = at == 0 ? -1 : open[at - 1];
        open.length = at;
      } else if (type == _reset) {
        for (final o in open) {
          match[o] = i;
        }
        open.clear();
      }
    }
  }

  // Small questions about the tokens.

  bool _is(int i, String text) =>
      i >= 0 && i < count && types[i] != _literal && texts[i] == text;

  bool _isWord(int i, String text) =>
      i >= 0 && i < count && types[i] == _word && texts[i] == text;

  bool _isBrace(int i) =>
      i >= 0 && i < count && types[i] == _open && texts[i].startsWith('{');

  bool _isColon(int i) => _is(i, ':') || _is(i, '::');

  bool _isNamed(int i) =>
      i >= 0 &&
      i < count &&
      types[i] <= _member &&
      _identifier.hasMatch(texts[i]);

  bool _isDot(int i) =>
      i >= 0 &&
      i < count &&
      types[i] == _operator &&
      (texts[i] == '.' || texts[i] == '?.' || texts[i] == '!.');

  /// After the bracket at [i].
  int _past(int i) => match[i] < count ? match[i] + 1 : count;

  /// Whether the token at [i], the first on its line, starts a new statement.
  bool _startsStatement(int i) {
    final before = i - 1;
    if (types[before] == _operator &&
        texts[before] != '++' &&
        texts[before] != '--') {
      return false;
    }
    if (types[before] == _tag || types[i] == _tag) return false;
    if (types[before] == _word && _continuing.contains(texts[before])) {
      return false;
    }
    if (types[i] == _operator) {
      return const {'++', '--', '!', '~', '@'}.contains(texts[i]);
    }
    if (types[i] == _word) return !_continuing.contains(texts[i]);
    if (types[i] == _open) return texts[i].startsWith('{');
    return true;
  }

  /// Where the expression at [start] ends. A type ends at `=` too, and one that
  /// a function returns at its body.
  int _expressionEnd(int start, {bool isType = false, bool isReturn = false}) {
    var i = start;
    while (i < count) {
      final type = types[i];
      if (type == _close || type == _reset) return i;
      if (type == _operator) {
        final text = texts[i];
        if (text == ',' || text == ';') return i;
        if (isType && text == '=') return i;
        if (isReturn && text == '=>') return i;
      }
      if (i > start) {
        if (isReturn && _isBrace(i) && types[i - 1] != _operator) return i;
        if (lineStarts.contains(i) && _startsStatement(i)) return i;
      }
      i = type == _open ? _past(i) : i + 1;
    }
    return count;
  }

  // Finding the scopes and what they declare.

  void _findScopes() {
    final open = <(_Scope, int)>[(global, count + 1)];
    for (var i = 0; i < count; i++) {
      while (open.last.$2 <= i) {
        open.removeLast();
      }
      void enter() {
        final coming = _coming.remove(i);
        if (coming != null) open.addAll(coming);
      }

      enter();
      final scope = open.last.$1;
      scopeOf[i] = scope;
      _readConstAssertion(i, scope);
      if (_handled.contains(i)) continue;
      switch (types[i]) {
        case _word:
          _readWord(i, scope);
        case _name || _typeName || _member:
          _readName(i, scope);
        case _open when texts[i] == '(':
          _readParenthesis(i, scope);
        case _open when texts[i].startsWith('{') && !_bodies.contains(i):
          open.add((_Scope(scope), _past(i)));
      }
      // An arrow function starts at the token that was just read.
      enter();
    }
  }

  /// The `const` in `as const` counts as a type.
  void _readConstAssertion(int i, _Scope scope) {
    if (_isWord(i, 'const') && _isWord(i - 1, 'as')) {
      _handled.add(i);
      _references
          .add(_Reference(i, scope, binding: _Binding(NameKind.type)));
    }
  }

  void _comes(int start, _Scope scope, int end) {
    (_coming[start] ??= []).add((scope, end));
  }

  void _readWord(int i, _Scope scope) {
    if (_isDot(i - 1)) return;
    switch (texts[i]) {
      case 'import':
        if (!_is(i + 1, '(') && !_isDot(i + 1)) _readImport(i, scope);
      case 'export':
        _readExport(i);
      case 'const' when _isWord(i + 1, 'enum'):
        break;
      case 'const' || 'using':
        _readVariables(i + 1, scope, NameKind.constant);
      case 'let':
        _readVariables(i + 1, scope, NameKind.variable);
      case 'var':
        _readVariables(i + 1, scope.ofFunction, NameKind.variable);
      case 'function':
        _readFunction(i, scope);
      case 'class':
        _readClass(i, scope);
      case 'enum' || 'interface' || 'type' || 'namespace' || 'module':
        _readType(i, scope);
      case 'constructor' when _is(i + 1, '('):
        _readBody(i + 1, scope);
      case 'catch' when _is(i + 1, '('):
        final inner = _Scope(scope);
        final end = _past(i + 1);
        _comes(i + 1, inner, _isBrace(end) ? _past(end) : end);
        _readPattern(i + 2, inner, NameKind.variable);
      case 'for':
        final head = _isWord(i + 1, 'await') ? i + 2 : i + 1;
        if (!_is(head, '(')) return;
        final body = _past(head);
        _comes(head, _Scope(scope),
            _isBrace(body) ? _past(body) : _expressionEnd(body));
      case 'get' || 'set' || 'static' || 'async' || 'of':
        // These are names where nothing else can be meant.
        if (_is(i + 1, '(') && _isMemberPosition(i)) _readMethod(i, scope);
    }
  }

  /// `import` with what it brings in, which stays as the grammar has it.
  void _readImport(int i, _Scope scope) {
    var end = i + 1;
    while (end < count && !_is(end, 'from')) {
      if (types[end] == _literal || types[end] == _close || _is(end, ';')) {
        return;
      }
      _handled.add(end);
      end = types[end] == _open ? _past(end) : end + 1;
    }
    final kind = _moduleKind(end + 1);
    for (var k = i + 1; k < end; k++) {
      _handled.add(k);
      if (!_isNamed(k) || _is(k + 1, 'as') || _is(k, 'type')) continue;
      final isWhole = around[k] == around[i];
      scope.declare(
          texts[k], _Binding(isWhole ? kind : NameKind.unknown, scope: scope));
    }
  }

  /// What the module whose name is the text at [i] is, imported as a whole.
  NameKind _moduleKind(int i) {
    if (i >= count || types[i] != _literal) return NameKind.unknown;
    final text = texts[i];
    if (text.length < 3) return NameKind.unknown;
    final name = text.substring(1, text.length - 1);
    return _modules[name.startsWith('node:') ? name.substring(5) : name] ??
        NameKind.unknown;
  }

  void _readExport(int i) {
    final open = _isWord(i + 1, 'type') ? i + 2 : i + 1;
    if (!_isBrace(open)) return;
    if (!_is(_past(open), 'from')) return;
    for (var k = open; k < _past(open); k++) {
      _handled.add(k);
    }
  }

  /// `a = 1, { b, c } = d`, after `const`, `let` or `var`.
  void _readVariables(int i, _Scope scope, NameKind kind) {
    while (i < count) {
      var next = _patternEnd(i);
      if (next == i) return;
      if (_is(next, '!')) next++;
      int? type;
      if (_isColon(next)) {
        type = next + 1;
        next = _expressionEnd(type, isType: true);
      }
      int? value;
      if (_is(next, '=')) {
        value = next + 1;
        next = _expressionEnd(value);
      }
      _readPattern(i, scope, kind, value: value, type: type);
      if (!_is(next, ',')) return;
      i = next + 1;
    }
  }

  int _patternEnd(int i) {
    if (_isNamed(i)) return i + 1;
    if (_isBrace(i) || _is(i, '[')) return _past(i);
    return i;
  }

  /// Declares the names in a pattern like `{ a, b: [c] }`, or just a name.
  void _readPattern(int i, _Scope scope, NameKind kind,
      {int? value, int? type, List<Object?>? path}) {
    if (_isNamed(i)) {
      final binding = _Binding(kind,
          scope: scope, value: value, type: type, path: path);
      scope.declare(texts[i], binding);
      _handled.add(i);
      _references.add(_Reference(i, scope, binding: scope.names[texts[i]]));
      return;
    }
    final isObject = _isBrace(i);
    if (!isObject && !_is(i, '[')) return;
    if (isObject) _bodies.add(i);
    final end = match[i];
    var index = 0;
    for (var k = i + 1; k < end; k++) {
      void read(int at, Object? step) => _readPattern(at, scope, kind,
          value: value, type: type, path: [...?path, step]);
      if (_is(k, ',')) {
        index++;
        continue;
      }
      if (_is(k, '...')) {
        read(k + 1, null);
        k = _patternEnd(k + 1);
      } else if (!isObject) {
        read(k, index);
        k = _patternEnd(k);
      } else if (_is(k, '[')) {
        k = _past(k);
        if (_isColon(k)) {
          read(k + 1, null);
          k = _patternEnd(k + 1);
        }
      } else if (_isColon(k + 1)) {
        _handled.add(k);
        read(k + 2, texts[k]);
        k = _patternEnd(k + 2);
      } else {
        read(k, texts[k]);
        k++;
      }
      while (k < end && !_is(k, ',')) {
        k = types[k] == _open ? _past(k) : k + 1;
      }
      k--;
    }
  }

  /// Declares the parameters between the parentheses at [open].
  void _readParameters(int open, _Scope scope, {bool resolves = false}) {
    final end = match[open];
    var i = open + 1;
    while (i < end) {
      while (i < end &&
          (_modifiers.contains(texts[i]) && _patternEnd(i + 1) > i + 1 ||
              _is(i, '...'))) {
        _handled.add(i);
        i++;
      }
      if (_is(i, '@')) {
        i += 2;
        if (_is(i, '(')) i = _past(i);
        continue;
      }
      var next = _patternEnd(i);
      if (next == i && _isWord(i, 'this')) next++;
      if (_is(next, '?') || _is(next, '?:')) next++;
      int? type;
      if (_isColon(next) || _is(next - 1, '?:')) {
        type = _isColon(next) ? next + 1 : next;
        next = _expressionEnd(type, isType: true);
      }
      int? value;
      if (_is(next, '=')) {
        value = next + 1;
        next = _expressionEnd(value);
      }
      if (_isWord(i, 'this')) {
        _references.add(
            _Reference(i, scope, binding: _Binding(NameKind.variable)));
      } else {
        _readPattern(i, scope, resolves ? NameKind.function : NameKind.variable,
            value: value, type: type);
      }
      while (next < end && !_is(next, ',')) {
        next = types[next] == _open ? _past(next) : next + 1;
      }
      i = next + 1;
    }
  }

  void _readFunction(int i, _Scope scope) {
    var next = i + 1;
    if (_is(next, '*')) next++;
    int? name;
    if (_isNamed(next)) name = next++;
    if (_is(next, '<')) next = _past(next);
    final binding = _Binding(NameKind.function, scope: scope);
    if (name != null) {
      _handled.add(name);
      _references.add(_Reference(name, scope, binding: binding));
    }
    if (!_is(next, '(')) {
      if (name != null) scope.declare(texts[name], binding);
      return;
    }
    final inner = _readBody(next, scope);
    if (name == null) return;
    // The name of a function that is itself a value is only known inside it.
    final isDeclared = _isDeclaration(i);
    (isDeclared ? scope : inner).declare(texts[name], binding);
    if (isDeclared) inner.function = binding;
  }

  /// Whether the `function` or `class` at [i] starts a statement.
  bool _isDeclaration(int i) {
    var before = i - 1;
    while (before >= 0 &&
        types[before] == _word &&
        const {'abstract', 'async', 'declare', 'default', 'export'}
            .contains(texts[before])) {
      before--;
    }
    if (before < 0 || types[before] == _reset || _is(before, ';')) return true;
    if (types[before] == _close) {
      return lineStarts.contains(before + 1) || _is(before, '}');
    }
    if (_isBrace(before)) return texts[before] != _hole;
    if (_is(before, ':')) return true;
    return types[before] != _operator &&
        types[before] != _open &&
        lineStarts.contains(before + 1) &&
        !_isWord(before, 'return');
  }

  /// The parameters at [open] and the body after them.
  _Scope _readBody(int open, _Scope scope, {_Shape? self}) {
    final inner = _Scope(scope, isFunction: true, self: self);
    var end = _past(open);
    if (_isColon(end)) {
      end = _expressionEnd(end + 1, isType: true, isReturn: true);
    }
    _comes(open, inner, _isBrace(end) ? _past(end) : end);
    _readParameters(open, inner);
    return inner;
  }

  /// Whether the `(` at [i] starts an arrow function.
  void _readParenthesis(int i, _Scope scope) {
    var next = _past(i);
    if (_is(next, '::')) {
      next = _expressionEnd(next + 1, isType: true, isReturn: true);
    }
    if (_is(next, '=>')) _readArrow(i, next, scope);
  }

  /// Whether the arrow function at [i] is the one in
  /// `new Promise((resolve, reject) => ...)`.
  bool _isExecutor(int i) {
    if (_isWord(i - 1, 'async')) i--;
    if (!_is(i - 1, '(')) return false;
    var before = i - 2;
    if (_is(before, '>') && match[before] >= 0) before = match[before] - 1;
    return _is(before, 'Promise') && _isWord(before - 1, 'new');
  }

  void _readArrow(int start, int arrow, _Scope scope) {
    final body = arrow + 1;
    final inner = _Scope(scope, isFunction: true);
    _comes(start, inner, _isBrace(body) ? _past(body) : _expressionEnd(body));
    if (_is(start, '(')) {
      _readParameters(start, inner, resolves: _isExecutor(start));
    } else {
      _readPattern(start, inner,
          _isExecutor(start) ? NameKind.function : NameKind.variable);
    }
  }

  void _readClass(int i, _Scope scope) {
    var next = i + 1;
    final binding = _Binding(NameKind.type, scope: scope);
    if (_isNamed(next)) {
      _handled.add(next);
      scope.declare(texts[next], binding);
      _references.add(_Reference(next, scope, binding: binding));
      next++;
    }
    int? parent;
    while (next < count && !_isBrace(next)) {
      if (types[next] == _close || types[next] == _reset || _is(next, ';')) {
        return;
      }
      if (_isWord(next, 'extends') && _isNamed(next + 1)) {
        parent = next + 1;
        while (_isDot(parent! + 1) && _isNamed(parent + 2)) {
          parent += 2;
        }
      }
      next = types[next] == _open ? _past(next) : next + 1;
    }
    if (next >= count) return;
    _bodies.add(next);
    binding
      ..statics = (_Shape(_ShapeKind.statics, next, scope)..parent = parent)
      ..instance = (_Shape(_ShapeKind.instance, next, scope)..parent = parent);
    _classes[next] = (binding.statics!, binding.instance!);
    _comes(next, _Scope(scope, self: binding.instance), _past(next));
  }

  void _readType(int i, _Scope scope) {
    if (!_isNamed(i + 1) || lineStarts.contains(i + 1)) return;
    final name = i + 1;
    final binding = _Binding(NameKind.type, scope: scope);
    _handled.add(name);
    scope.declare(texts[name], binding);
    _references.add(_Reference(name, scope, binding: binding));
    var next = name + 1;
    if (_is(next, '<')) next = _past(next);
    if (texts[i] == 'type') {
      if (_is(next, '=')) {
        binding.instance = _Shape(_ShapeKind.type, next + 1, scope);
      }
      return;
    }
    int? parent;
    while (next < count && !_isBrace(next)) {
      if (types[next] == _close || types[next] == _reset || _is(next, ';')) {
        return;
      }
      if (_isWord(next, 'extends') && _isNamed(next + 1)) {
        parent = next + 1;
        while (_isDot(parent! + 1) && _isNamed(parent + 2)) {
          parent += 2;
        }
      }
      next = types[next] == _open ? _past(next) : next + 1;
    }
    if (next >= count) return;
    switch (texts[i]) {
      case 'enum':
        _bodies.add(next);
        binding.statics = _Shape(_ShapeKind.members, next, scope);
        for (var k = next + 1; k < match[next]; k++) {
          if (_isNamed(k) && (_is(k - 1, ',') || k == next + 1)) {
            _handled.add(k);
          }
        }
      case 'interface':
        _bodies.add(next);
        binding.instance = _Shape(_ShapeKind.instance, next, scope)
          ..parent = parent;
    }
  }

  /// Whether the name at [i] can be one of a member: in an object or a class.
  bool _isMemberPosition(int i) {
    final open = around[i];
    if (!_isBrace(open) || texts[open] == _hole) return false;
    if (_classes.containsKey(open)) return true;
    if (texts[open] != _object) return false;
    var before = i - 1;
    while (before > open &&
        (_is(before, '*') || _modifiers.contains(texts[before]))) {
      before--;
    }
    return before == open || _is(before, ',');
  }

  /// The method whose name is at [i].
  void _readMethod(int i, _Scope scope) {
    _handled.add(i);
    var next = i + 1;
    if (_is(next, '<')) next = _past(next);
    if (!_is(next, '(')) return;
    var isStatic = false;
    var isAccessor = false;
    for (var k = i - 1; k >= 0 && _modifiers.contains(texts[k]); k--) {
      if (texts[k] == 'static') isStatic = true;
      if (texts[k] == 'get' || texts[k] == 'set') isAccessor = true;
    }
    final open = around[i];
    final shapes = _classes[open];
    final self = shapes == null
        ? _objects[open] ??= _Shape(_ShapeKind.object, open, scope)
        : isStatic
            ? shapes.$1
            : shapes.$2;
    if (_isNamed(i)) {
      _references.add(_Reference(i, scope,
          binding: _Binding(
              isAccessor ? NameKind.variable : NameKind.function)));
    }
    _readBody(next, scope, self: self);
  }

  final _objects = <int, _Shape>{};

  bool _isSpread(int open) =>
      _spreads.contains(open) ||
      texts[open] == _hole && _is(open + 1, '...') ||
      texts[open] != _hole && _spreads.contains(around[open]);

  void _readName(int i, _Scope scope) {
    if (_isDot(i - 1)) {
      _readProperty(i, scope);
      return;
    }
    if (_is(i + 1, '=>') && types[i] == _name) {
      _readArrow(i, i + 1, scope);
      return;
    }
    final next = _is(i + 1, '<') ? _past(i + 1) : i + 1;
    if (_is(next, '(') && _isMemberPosition(i)) {
      final body = _past(next);
      if (_classes.containsKey(around[i]) || _isBrace(body) || _isColon(body)) {
        _readMethod(i, scope);
        return;
      }
    }
    if (types[i] == _member) {
      _readField(i, scope);
      return;
    }
    if (types[i] == _typeName) return;
    if (_classes.containsKey(around[i]) && _isField(i)) return;
    if (texts[around[i] < 0 ? i : around[i]] == _object &&
        (i - 1 == around[i] || _is(i - 1, ','))) {
      if (_isColon(i + 1)) {
        _references.add(_Reference(i, scope, isKey: true));
        return;
      }
      if (_is(i + 1, ',') || i + 1 == match[around[i]] || _is(i + 1, '=')) {
        _references.add(_Reference(i, scope, isKey: true));
        return;
      }
    }
    if (_isWord(i - 1, 'as') && _isNamed(i - 2) && _isBrace(around[i])) {
      // export { name as other }
      _references.add(_Reference(i, scope, binding: scope.find(texts[i - 2])));
      return;
    }
    _references.add(_Reference(i, scope));
  }

  /// Whether the name at [i] in a class starts a field.
  bool _isField(int i) =>
      i - 1 == around[i] ||
      lineStarts.contains(i) && !_is(i - 1, '=') ||
      _is(i - 1, ';') ||
      _modifiers.contains(texts[i - 1]);

  /// A field where a class or type declares it.
  void _readField(int i, _Scope scope) {
    if (types[around[i] < 0 ? i : around[i]] == _open &&
        texts[around[i]] == _object) {
      return;
    }
    var kind = NameKind.variable;
    for (var k = i - 1; k >= 0 && _modifiers.contains(texts[k]); k--) {
      if (texts[k] == 'readonly') kind = NameKind.constant;
    }
    final next = _is(i + 1, '?') || _is(i + 1, '!') ? i + 2 : i + 1;
    if (!_isColon(next)) {
      if (kind == NameKind.variable) return;
    }
    _references.add(_Reference(i, scope,
        binding: _Binding(kind,
            scope: scope, type: _isColon(next) ? next + 1 : null)));
  }

  void _readProperty(int i, _Scope scope) {
    _references.add(_Reference(i, scope));
    if (!_is(i + 1, '=')) {
      if (_is(i, 'prototype') && _isNamed(i - 2)) _prototypes.add(i - 2);
      return;
    }
    if (_isWord(i - 2, 'this')) {
      scope.thisShape?.assigned.putIfAbsent(texts[i],
          () => _Binding(NameKind.variable, scope: scope, value: i + 2));
      for (_Scope? s = scope; s != null; s = s.parent) {
        if (s.function != null) s.function!.isConstructor = true;
        if (s.function != null || s.self != null) break;
      }
    } else if (_isNamed(i - 2) && !_isDot(i - 3)) {
      (_is(i, 'prototype') ? _prototypes : _owners).add(i - 2);
    }
  }

  /// The names in `name.prototype`, and in `name.member = value`.
  final _prototypes = <int>[];
  final _owners = <int>[];

  // Looking up the names.

  NameKind _kindOf(_Reference reference) {
    final i = reference.token;
    if (reference.isKey) return _kindOfKey(reference);
    if (_isDot(i - 1) && reference.binding == null) {
      if (isJavaScript && _isRebound(i)) return NameKind.unknown;
      final member = _memberAt(i, reference.scope);
      return member == null ? NameKind.unknown : _kindOfBinding(member, i);
    }
    final binding = reference.binding ?? reference.scope.find(texts[i]);
    if (binding != null) {
      return _kindOfBinding(binding, i, isDeclared: reference.binding != null);
    }
    final kind = _globals[texts[i]] ?? NameKind.unknown;
    return kind == NameKind.variable && _isCalled(i) ? NameKind.function : kind;
  }

  NameKind _kindOfBinding(_Binding binding, int i, {bool isDeclared = false}) {
    final kind = binding.kind;
    if (kind == NameKind.function) {
      return binding.isConstructor && isJavaScript ? NameKind.type : kind;
    }
    if (kind != NameKind.variable && kind != NameKind.constant) return kind;
    if (isJavaScript && binding.path == null && _isRequire(binding.value)) {
      final module = _moduleKind(binding.value! + 2);
      if (module != NameKind.function) return module;
    }
    if (isJavaScript && binding.path != null && _isRequire(binding.value)) {
      return NameKind.unknown;
    }
    final value = _valueOf(binding);
    if (value.isClass ||
        isJavaScript && binding.isConstructor && value.isFunction) {
      return NameKind.type;
    }
    return value.isFunction && !binding.hasMembers ||
            !isDeclared && _isCalled(i)
        ? NameKind.function
        : kind;
  }

  NameKind _kindOfKey(_Reference reference) {
    final i = reference.token;
    final value = _isColon(i + 1)
        ? _evaluate(i + 2, reference.scope)
        : _evaluateName(i, reference.scope);
    if (value.isClass) return NameKind.type;
    return value.isFunction ? NameKind.function : NameKind.variable;
  }

  /// Whether the name at [i] is the first one in
  /// `this.close = this.close.bind(this)`. VS Code can't tell what it is.
  bool _isRebound(int i) =>
      _isWord(i - 2, 'this') &&
      _is(i + 1, '=') &&
      _isWord(i + 2, 'this') &&
      _is(i + 6, 'bind') &&
      texts[i + 4] == texts[i];

  /// Whether the value at [i] is all of `require('name')`.
  bool _isRequire(int? i) =>
      i != null &&
      _is(i, 'require') &&
      _is(i + 1, '(') &&
      _past(i + 1) == _expressionEnd(i);

  /// Whether the name at [i] is that of a function being called.
  bool _isCalled(int i) {
    var next = i + 1;
    if (_is(next, '?.')) next++;
    if (_is(next, '<')) next = _past(next);
    if (!_is(next, '(')) return false;
    var first = i;
    while (_isDot(first - 1) && first >= 2) {
      first -= 2;
    }
    return !_isWord(first - 1, 'new');
  }

  /// The member that the name at [i], after a dot, stands for.
  _Binding? _memberAt(int i, _Scope scope) {
    final object = i - 2;
    if (_isNamed(object) &&
        !_isDot(object - 1) &&
        scope.find(texts[object]) == null) {
      if (_is(object, 'console')) return _Binding(NameKind.function);
      final isWindow =
          const {'globalThis', 'self', 'window'}.contains(texts[object]);
      if (isWindow || _is(object, 'document')) {
        var kind = _globals[texts[i]];
        // window.onload = ...
        if (kind == NameKind.variable && texts[i].startsWith('on')) {
          kind = NameKind.function;
        } else if (!isWindow) {
          kind = null;
        }
        return kind == null ? null : _Binding(kind);
      }
    }
    final shape = _shapeBefore(i, scope);
    return shape == null ? null : _find(shape, texts[i]);
  }

  /// What is known about the object before the dot in front of [i].
  _Shape? _shapeBefore(int i, _Scope scope) {
    final object = i - 2;
    if (_isWord(object, 'this')) return scope.thisShape;
    if (!_isNamed(object)) return null;
    if (_isDot(object - 1)) {
      final member = _memberAt(object, scope);
      return member == null ? null : _valueOf(member).shape;
    }
    final binding = scope.find(texts[object]);
    if (binding == null) return null;
    return binding.statics ?? _valueOf(binding).shape;
  }

  _Binding? _find(_Shape shape, String name, [int depth = 0]) {
    final members = shape._members ??= _readMembers(shape);
    final member = members[name] ?? shape.assigned[name];
    if (member != null || shape.parent == null || depth > 8) return member;
    final parent = shape.scope.find(texts[shape.parent!]);
    final next = shape.kind == _ShapeKind.statics
        ? parent?.statics
        : parent?.instance;
    if (next != null) return _find(next, name, depth + 1);
    final isComponent = shape.kind == _ShapeKind.instance &&
        (_is(shape.parent!, 'Component') || _is(shape.parent!, 'PureComponent'));
    return isComponent ? _component[name] : null;
  }

  Map<String, _Binding> _readMembers(_Shape shape) {
    final members = <String, _Binding>{};
    if (!_isBrace(shape.open)) return members;
    final isClass = _classes.containsKey(shape.open);
    final isObject = shape.kind == _ShapeKind.object;
    final end = match[shape.open];
    final scope = shape.open + 1 < count && scopeOf[shape.open + 1] != null
        ? scopeOf[shape.open + 1]!
        : shape.scope;
    var i = shape.open + 1;
    while (i < end) {
      final first = i;
      var isStatic = false;
      var isReadonly = false;
      var isAccessor = false;
      while (_modifiers.contains(texts[i]) &&
          !(types[i + 1 < count ? i + 1 : i] == _operator &&
              !_is(i + 1, '*')) &&
          !_is(i + 1, '(')) {
        isStatic |= texts[i] == 'static';
        isReadonly |= texts[i] == 'readonly';
        isAccessor |= texts[i] == 'get' || texts[i] == 'set';
        if (++i >= end) return members;
      }
      if (_is(i, '*') && ++i >= end) return members;
      if (_isWord(i, 'constructor')) {
        if (_is(i + 1, '(')) {
          if (shape.kind == _ShapeKind.instance) {
            _readParameterProperties(i + 1, members, scope);
          }
          i = _afterMethod(i + 1);
          continue;
        }
      }
      if (types[i] != _open && types[i] != _operator) {
        var name = texts[i];
        if (types[i] == _literal && name.length > 2) {
          name = name.substring(1, name.length - 1);
        }
        var next = i + 1;
        var isTyped = false;
        if (_is(next, '?') || _is(next, '!') || _is(next, '?:')) {
          isTyped = _is(next, '?:');
          next++;
        }
        final belongs = !isClass ||
            isStatic == (shape.kind == _ShapeKind.statics);
        void add(_Binding binding) {
          if (belongs) members.putIfAbsent(name, () => binding);
        }

        final kind = isReadonly || shape.kind == _ShapeKind.members
            ? NameKind.constant
            : NameKind.variable;
        if (_is(next, '(') || _is(next, '<')) {
          add(_Binding(isAccessor ? NameKind.variable : NameKind.function));
          i = _afterMethod(next);
          continue;
        }
        if (isObject) {
          add(_Binding(kind,
              scope: scope, value: _isColon(next) ? next + 1 : i));
        } else {
          int? type;
          if (_isColon(next) || isTyped) {
            type = isTyped ? next : next + 1;
            next = _expressionEnd(type, isType: true);
          }
          add(_Binding(kind,
              scope: scope, type: type, value: _is(next, '=') ? next + 1 : null));
        }
        i = next;
      }
      // On to the next member.
      while (i < end && !_is(i, ',') && !_is(i, ';')) {
        if (!isObject &&
            i > first &&
            lineStarts.contains(i) &&
            _startsStatement(i)) {
          break;
        }
        i = types[i] == _open ? _past(i) : i + 1;
      }
      if (i == first || _is(i, ',') || _is(i, ';')) i++;
    }
    return members;
  }

  /// After the method with its parameters or type parameters at [i].
  int _afterMethod(int i) {
    if (_is(i, '<')) i = _past(i);
    if (_is(i, '(')) i = _past(i);
    if (_isColon(i)) i = _expressionEnd(i + 1, isType: true, isReturn: true);
    if (_isBrace(i)) i = _past(i);
    if (_is(i, ',') || _is(i, ';')) i++;
    return i;
  }

  /// `constructor(private name: string)` declares a member too.
  void _readParameterProperties(
      int open, Map<String, _Binding> members, _Scope scope) {
    for (var i = open + 1; i < match[open]; i++) {
      if (around[i] != open || !_modifiers.contains(texts[i])) continue;
      var isReadonly = false;
      while (_modifiers.contains(texts[i]) && i + 1 < match[open]) {
        isReadonly |= texts[i] == 'readonly';
        i++;
      }
      if (!_isNamed(i)) continue;
      final next = _is(i + 1, '?') ? i + 2 : i + 1;
      members.putIfAbsent(
          texts[i],
          () => _Binding(isReadonly ? NameKind.constant : NameKind.variable,
              scope: scope, type: _isColon(next) ? next + 1 : null));
    }
  }

  // Working out what a value is.

  _Value _valueOf(_Binding binding) {
    final known = binding._known;
    if (known != null) return known;
    if (binding._busy) return _Value.unknown;
    binding._busy = true;
    final value = binding._known = _compute(binding);
    binding._busy = false;
    return value;
  }

  _Value _compute(_Binding binding) {
    final scope = binding.scope;
    if (scope == null) {
      return switch (binding.kind) {
        NameKind.function => _Value.function,
        NameKind.type => const _Value(isClass: true),
        _ => _Value.unknown,
      };
    }
    if (binding.kind == NameKind.function) {
      return binding.isConstructor && isJavaScript
          ? const _Value(isClass: true)
          : _Value.function;
    }
    if (binding.kind == NameKind.type) {
      return binding.statics == null
          ? _Value.unknown
          : _Value(isClass: true, shape: binding.statics);
    }
    final path = binding.path;
    var value = _Value.unknown;
    if (binding.type != null) {
      value = _evaluateType(binding.type!, scope);
    } else if (binding.value != null) {
      if (path != null && path.length == 1 && path.first is int) {
        final hook = _hookAt(binding.value!);
        if (hook != null && _hooks[hook] == path.first) return _Value.function;
      }
      if (path != null && path.length == 1 && _isReact(binding.value!, scope)) {
        // const { useState } = React
        final name = path.first;
        return name is String && name[0].toLowerCase() == name[0]
            ? _Value.function
            : _Value.unknown;
      }
      value = _evaluate(binding.value!, scope);
    }
    for (final step in path ?? const <Object?>[]) {
      final shape = value.shape;
      if (shape == null || step is! String) return _Value.unknown;
      final member = _find(shape, step);
      if (member == null) return _Value.unknown;
      value = _valueOf(member);
    }
    return value;
  }

  bool _isReact(int i, _Scope scope) =>
      _is(i, 'React') &&
      !_isDot(i + 1) &&
      (scope.find('React')?.kind ?? NameKind.module) == NameKind.module;

  /// The hook that is called at [i], as `useState` or `React.useState`.
  String? _hookAt(int i) {
    if (_is(i, 'React') && _isDot(i + 1)) i += 2;
    if (!_isNamed(i) || !_hooks.containsKey(texts[i])) return null;
    final next = _is(i + 1, '<') ? _past(i + 1) : i + 1;
    return _is(next, '(') ? texts[i] : null;
  }

  _Value _evaluateName(int i, _Scope scope) {
    final binding = scope.find(texts[i]);
    if (binding != null) return _valueOf(binding);
    return switch (_globals[texts[i]]) {
      NameKind.function => _Value.function,
      NameKind.type => const _Value(isClass: true),
      _ => _Value.unknown,
    };
  }

  _Value _evaluate(int start, _Scope scope, [int depth = 0]) {
    if (start >= count || depth > 20) return _Value.unknown;
    var end = _expressionEnd(start);
    for (var i = start + 1; i < end; i = types[i] == _open ? _past(i) : i + 1) {
      if (types[i] == _word &&
          (texts[i] == 'as' || texts[i] == 'satisfies') &&
          !_isDot(i - 1)) {
        end = i;
      }
    }
    if (_isWord(start, 'async') && start + 1 < end) start++;
    if (_isWord(start, 'function')) return _endsCalled(start, end);
    if (_isWord(start, 'class')) {
      for (var i = start + 1; i < end; i++) {
        final shapes = _classes[i];
        if (shapes != null) return _Value(isClass: true, shape: shapes.$1);
      }
      return const _Value(isClass: true);
    }
    if (_is(start, '<') || _is(start, '(')) {
      final parameters = _is(start, '<') ? _past(start) : start;
      if (_is(parameters, '(')) {
        var next = _past(parameters);
        if (_is(next, '::')) {
          next = _expressionEnd(next + 1, isType: true, isReturn: true);
        }
        if (_is(next, '=>')) return _Value.function;
        if (next == end) return _evaluate(parameters + 1, scope, depth + 1);
      }
      return _Value.unknown;
    }
    if (_isWord(start, 'new') && _isNamed(start + 1)) {
      final next = _is(start + 2, '<') ? _past(start + 2) : start + 2;
      if (next != end && !(_is(next, '(') && _past(next) == end)) {
        return _Value.unknown;
      }
      return _Value(shape: scope.find(texts[start + 1])?.instance);
    }
    if (_isBrace(start) && _past(start) == end) {
      return _Value(
          shape: _objects[start] ??=
              _Shape(_ShapeKind.object, start, scope));
    }
    if (_isWord(start, 'this') && start + 1 == end) {
      return _Value(shape: scope.thisShape);
    }
    if (!_isNamed(start) && !_isWord(start, 'this')) return _Value.unknown;
    if (_is(start + 1, '=>')) return _Value.function;
    if (start + 1 == end) return _evaluateName(start, scope);
    if (_is(start, 'require') && _is(start + 1, '(')) {
      return switch (_moduleKind(start + 2)) {
        NameKind.function => _Value.function,
        NameKind.module => const _Value(isClass: true), // the same color
        _ => _Value.unknown,
      };
    }
    final hook = _hookAt(start);
    if (hook != null && _hooks[hook] == null) return _Value.function;
    if (_is(start, 'Object') && _is(start + 2, 'freeze') && _is(start + 3, '(')) {
      return _evaluate(start + 4, scope, depth + 1);
    }
    // name.name.name, or name.bind(...)
    var last = start;
    while (_isDot(last + 1) && _isNamed(last + 2)) {
      last += 2;
    }
    if (last == start) return _Value.unknown;
    if (last + 1 == end) {
      final member = _memberAt(last, scope);
      return member == null ? _Value.unknown : _valueOf(member);
    }
    if (_is(last, 'bind') && _is(last + 1, '(') && _past(last + 1) == end) {
      final target = last - 2;
      final value = target == start
          ? _evaluateName(target, scope)
          : _memberValue(target, scope);
      if (value.isFunction) return value;
    }
    return _Value.unknown;
  }

  _Value _memberValue(int i, _Scope scope) {
    final member = _memberAt(i, scope);
    return member == null ? _Value.unknown : _valueOf(member);
  }

  /// A `function` is one, unless it is called right away.
  _Value _endsCalled(int start, int end) {
    for (var i = start + 1; i < end; i++) {
      if (_is(i, '(')) {
        i = _past(i);
        if (_isColon(i)) i = _expressionEnd(i + 1, isType: true, isReturn: true);
        if (_isBrace(i) && _past(i) < end) return _Value.unknown;
        break;
      }
    }
    return _Value.function;
  }

  _Value _evaluateType(int start, _Scope scope, [int depth = 0]) {
    if (start >= count || depth > 20) return _Value.unknown;
    final end = _expressionEnd(start, isType: true);
    if (_is(start, '|')) start++;
    if (_is(start, '(') || _is(start, '<')) {
      final open = _is(start, '<') ? _past(start) : start;
      if (_is(open, '(')) {
        final next = _past(open);
        if (_is(next, '=>')) return _Value.function;
        // (() => void) | null
        if (next == end || _is(next, '|')) {
          return _evaluateType(open + 1, scope, depth + 1);
        }
      }
      return _Value.unknown;
    }
    var value = _Value.unknown;
    var next = start + 1;
    if (_isBrace(start)) {
      next = _past(start);
      value = _Value(
          shape: _objects[start] ??= _Shape(_ShapeKind.type, start, scope));
    } else if (_isNamed(start)) {
      if (_is(next, '<')) next = _past(next);
      final instance = scope.find(texts[start])?.instance;
      if (instance != null) {
        value = instance.kind == _ShapeKind.type && !_isBrace(instance.open)
            ? _evaluateType(instance.open, instance.scope, depth + 1)
            : _Value(shape: instance);
      }
    }
    if (next == end) return value;
    if (!_is(next, '|')) return _Value.unknown;
    if (value.isFunction) return value;
    final other = _evaluateType(next + 1, scope, depth + 1);
    return other.isFunction || value.shape == null ? other : value;
  }
}
