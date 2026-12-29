/// Works out what each name in a Python file stands for, so that a call to
/// `greet` is colored as a function because the file defines `greet` as one,
/// not because of the brackets after it. A TextMate grammar can't do that: it
/// only sees one line at a time. (VS Code needs its Python extension for it.)
///
/// [pythonNames] reads the whole file: it finds what every scope defines,
/// following Python's own scoping rules, and then looks up every name that is
/// used. What it can tell apart:
///
///  * names the file defines: functions, classes, parameters, variables,
///    `for`, `with`, `except`, `match` and `:=` targets, type parameters;
///  * another name for a type (`Pet = Dog`, `Point = namedtuple(...)`,
///    `Names = list[str]`);
///  * imports from the standard library, using the list in
///    `python_library.dart`, and Python's built-ins;
///  * members of the file's own classes, through `self`, the class, or a
///    variable known to hold an instance.
///
/// The rules are those of VS Code's Python extension, also where they look odd:
/// another name for a function is a variable, and so is a property.
///
/// Where it can't know (other libraries, attributes of unknown objects), it
/// goes by how the name is written and used: `np.zeros(3)` is a function
/// because it is called, `pd.DataFrame` a type because of its capitals. A name
/// that is defined nowhere stays [PythonNameKind.unknown] and keeps the color
/// the grammar gives it.
///
/// Code that is still being typed is the normal case, so nothing here ever
/// fails: what can't be read is skipped, and the rest still gets its answers.
library;

import 'dart:typed_data';

import 'python_library.dart';

enum PythonNameKind {
  /// Defined nowhere that this file shows.
  unknown,
  function,

  /// A class, or anything else that is used as a type.
  type,
  module,

  /// A variable, parameter or attribute.
  variable,

  /// A variable written in capitals or marked `Final`, or a member of an enum.
  constant,

  /// The name in `f(name=value)`.
  argument,

  /// Only in the list of the library: another name for a type, like
  /// `threading.Lock`. A type when it is imported, else a variable.
  alias,
}

/// The names in a file, in order. Offsets count from the start of the text.
class PythonNames {
  const PythonNames(this.starts, this.ends, this.kinds);

  final List<int> starts;
  final List<int> ends;
  final List<PythonNameKind> kinds;

  int get length => starts.length;
}

PythonNames pythonNames(String text) => _Analyzer(_tokenize(text)).run();

// Tokens. Operators that matter have a type of their own.
const _end = 0;
const _newline = 1;
const _indent = 2;
const _dedent = 3;
const _name = 4;
const _literal = 5;
const _open = 6; // ( [ { and an f-string or a field in one
const _close = 7;
const _comma = 8;
const _colon = 9;
const _semicolon = 10;
const _dot = 11;
const _equals = 12;
const _walrus = 13;
const _augmented = 14;
const _arrow = 15;
const _star = 16; // * and **
const _bar = 17;
const _ellipsis = 18;
const _operator = 19;

const _keywords = [
  // These only ever start a statement, so inside brackets that are never
  // closed they show where the next statement begins.
  'assert', 'break', 'class', 'continue', 'def', 'del', 'elif', 'except',
  'finally', 'global', 'import', 'nonlocal', 'pass', 'raise', 'return', 'try',
  'while', 'with',
  // The others.
  'False', 'None', 'True', 'and', 'as', 'async', 'await', 'else', 'for',
  'from', 'if', 'in', 'is', 'lambda', 'not', 'or', 'yield',
];
const _statementKeywords = 18;

final _ids = {for (final (i, word) in _keywords.indexed) word: i};

/// What a block's header starts with.
final _headers = {
  for (final word in [
    'async', 'class', 'def', 'elif', 'except', 'for', 'if', 'while', 'with', //
  ])
    _ids[word]!,
};

/// Words with more of the same expression on both sides.
final _continuing = {
  for (final word in [
    'and', 'as', 'else', 'for', 'if', 'in', 'is', 'not', 'or', //
  ])
    _ids[word]!,
};

const _startsLine = {_newline, _indent, _dedent, _semicolon};

final int _kAs = _ids['as']!;
final int _kAsync = _ids['async']!;
final int _kClass = _ids['class']!;
final int _kDef = _ids['def']!;
final int _kExcept = _ids['except']!;
final int _kFor = _ids['for']!;
final int _kFrom = _ids['from']!;
final int _kGlobal = _ids['global']!;
final int _kIf = _ids['if']!;
final int _kImport = _ids['import']!;
final int _kIn = _ids['in']!;
final int _kLambda = _ids['lambda']!;
final int _kNone = _ids['None']!;
final int _kNonlocal = _ids['nonlocal']!;
final int _kWith = _ids['with']!;

/// Deeper than this, Python itself gives up too.
const _maxBrackets = 200;
const _maxIndents = 100;
const _maxSpecs = 20;

class _Tokens {
  _Tokens(this.text);

  final String text;
  final type = <int>[];
  final start = <int>[];
  final end = <int>[];

  /// For a name, its number in [names], keywords first. For an opening
  /// bracket, the index of the token that closes it. For other brackets and
  /// operators, the character.
  final value = <int>[];

  /// Opening brackets with a `for` directly inside: comprehensions.
  final comprehensions = <int>{};

  final names = <String>[..._keywords];
  final _numbers = <String, int>{..._ids};

  int numberOf(String name) => _numbers.putIfAbsent(name, () {
        names.add(name);
        return names.length - 1;
      });

  int add(int type, int start, int end, [int value = -1]) {
    this.type.add(type);
    this.start.add(start);
    this.end.add(end);
    this.value.add(value);
    return this.type.length - 1;
  }
}

/// Reads [text] as if it is correct. If a bracket or f-string turns out never
/// to be closed, reads it again, now ending those where the next statement
/// seems to start.
_Tokens _tokenize(String text) {
  final first = _Tokenizer(text, const {})..run();
  if (first.unclosed.isEmpty) return first.tokens;
  return (_Tokenizer(text, first.unclosed)..run()).tokens;
}

class _Tokenizer {
  _Tokenizer(this.text, this.known) : tokens = _Tokens(text);

  final String text;

  /// The offsets of what a first reading found to be [unclosed].
  final Set<int> known;
  final unclosed = <int>{};

  final _Tokens tokens;

  /// Indices of the opening tokens around the current position.
  final _brackets = <int>[];

  final _indents = <int>[0];
  int _at = 0;
  int _ignoredBrackets = 0;

  /// How many format specs there are around the current position.
  int _specs = 0;

  int _code(int offset) => offset < text.length ? text.codeUnitAt(offset) : -1;

  void run() {
    _startLine();
    while (_at < text.length) {
      _token(null);
    }
    _closeAll(0);
    if (tokens.type.isNotEmpty && tokens.type.last != _newline) {
      tokens.add(_newline, _at, _at);
    }
    for (var i = 1; i < _indents.length; i++) {
      tokens.add(_dedent, _at, _at);
    }
    // Enough to look a few tokens ahead without checking.
    for (var i = 0; i < 4; i++) {
      tokens.add(_end, _at, _at);
    }
  }

  /// Ends the brackets above [depth] at the current position.
  void _closeAll(int depth) {
    while (_brackets.length > depth) {
      final open = _brackets.removeLast();
      unclosed.add(tokens.start[open]);
      tokens.value[open] = tokens.add(_close, _at, _at, 0);
    }
  }

  /// Measures the indentation of the line that starts here, skipping lines
  /// without code.
  void _startLine() {
    var column = 0;
    while (true) {
      final c = _code(_at);
      if (c == 0x20) {
        column++;
      } else if (c == 0x09) {
        column = (column ~/ 8 + 1) * 8;
      } else if (c == 0x0c || c == 0x0a) {
        column = 0;
      } else if (c == 0x23) {
        _skipComment();
        continue;
      } else if (c != 0x0d && c != 0xfeff) {
        if (c < 0) return;
        break;
      }
      _at++;
    }
    if (column > _indents.last) {
      if (_indents.length > _maxIndents) return;
      _indents.add(column);
      tokens.add(_indent, _at, _at);
    }
    while (column < _indents.last) {
      _indents.removeLast();
      tokens.add(_dedent, _at, _at);
    }
  }

  void _skipComment() {
    final next = text.indexOf('\n', _at);
    _at = next < 0 ? text.length : next;
  }

  /// Whether the line that starts at [offset], inside a bracket [open] that is
  /// never closed, looks like the next statement.
  bool _startsStatement(int offset, int open) {
    var column = 0;
    var at = offset;
    for (;; at++) {
      final c = _code(at);
      if (c == 0x20) {
        column++;
      } else if (c == 0x09) {
        column = (column ~/ 8 + 1) * 8;
      } else {
        break;
      }
    }
    final c = _code(at);
    if (c < 0 || c == 0x0a || c == 0x0d || c == 0x23) return false;
    if (c == 0x29 || c == 0x5d || c == 0x7d) return false;
    if (column <= _indents.last) return true;
    var end = at;
    while (_isNamePart(_code(end))) {
      end++;
    }
    final id = _ids[text.substring(at, end)];
    if (id != null) {
      if (id < _statementKeywords) return true;
      // Part of a comprehension, unless a block follows.
      final block = (id == _kFor || id == _kIf) && _endsInColon(end);
      return (block || !_continuing.contains(id)) && _endsHeader(open);
    }
    return (end > at || c == 0x22 || c == 0x27) && _endsHeader(open);
  }

  bool _endsInColon(int offset) {
    final next = text.indexOf('\n', offset);
    return text
        .substring(offset, next < 0 ? text.length : next)
        .trimRight()
        .endsWith(':');
  }

  /// Whether a line that was read up to here, with the unclosed bracket [open]
  /// in it, can be the whole header of a block: `def add(a, b`. The indented
  /// line after it is then the block's first.
  bool _endsHeader(int open) {
    final last = tokens.type.last;
    if (last != _name && last != _literal && last != _close) return false;
    if (last == _name && _continuing.contains(tokens.value.last)) return false;
    var first = open;
    while (first > 0 && !_startsLine.contains(tokens.type[first - 1])) {
      first--;
    }
    return tokens.type[first] == _name &&
        _headers.contains(tokens.value[first]);
  }

  /// Reads one token, or skips a space. In a field of an f-string, [field] is
  /// how many brackets there are around the field's own.
  void _token(int? field) {
    final start = _at;
    final c = text.codeUnitAt(start);

    if (c == 0x20 || c == 0x09 || c == 0x0d || c == 0x0c || c == 0xfeff) {
      _at++;
    } else if (c == 0x0a) {
      _at++;
      if (_brackets.isNotEmpty) {
        if (known.isEmpty || field != null) return;
        final first =
            _brackets.indexWhere((open) => known.contains(tokens.start[open]));
        if (first < 0 || !_startsStatement(_at, _brackets[first])) return;
        _closeAll(0);
      }
      _ignoredBrackets = 0;
      if (tokens.type.isNotEmpty && tokens.type.last != _newline) {
        tokens.add(_newline, start, start);
      }
      _startLine();
    } else if (c == 0x23) {
      _skipComment();
    } else if (c == 0x5c) {
      _at++;
      if (_code(_at) == 0x0d) _at++;
      if (_code(_at) == 0x0a) _at++;
    } else if (_isDigit(c) || c == 0x2e && _isDigit(_code(start + 1))) {
      _number();
      tokens.add(_literal, start, _at);
    } else if (c == 0x22 || c == 0x27) {
      _string(start, raw: false);
    } else if (_isNamePart(c)) {
      do {
        _at++;
      } while (_isNamePart(_code(_at)));
      final quote = _code(_at);
      if ((quote == 0x22 || quote == 0x27) && _at - start <= 2) {
        final prefix = text.substring(start, _at).toLowerCase();
        if (const {'f', 't', 'fr', 'rf', 'tr', 'rt'}.contains(prefix)) {
          _formatted(start, raw: prefix.length > 1);
          return;
        }
        if (const {'r', 'b', 'u', 'br', 'rb'}.contains(prefix)) {
          _string(start, raw: prefix.contains('r'));
          return;
        }
      }
      final id = tokens.numberOf(text.substring(start, _at));
      if (id == _kFor && _brackets.isNotEmpty) {
        tokens.comprehensions.add(_brackets.last);
      }
      tokens.add(_name, start, _at, id);
    } else {
      _operatorAt(start, c);
    }
  }

  void _operatorAt(int start, int c) {
    final next = _code(start + 1);
    var length = 1;
    var type = _operator;
    switch (c) {
      case 0x28 || 0x5b || 0x7b: // ( [ {
        _at++;
        if (_brackets.length >= _maxBrackets) {
          _ignoredBrackets++;
        } else {
          _brackets.add(tokens.add(_open, start, _at, c));
        }
        return;
      case 0x29 || 0x5d || 0x7d: // ) ] }
        _at++;
        if (_ignoredBrackets > 0) {
          _ignoredBrackets--;
          return;
        }
        final opener = c == 0x29 ? 0x28 : c - 2;
        // A field of an f-string only ends in [_formatted].
        final match = _brackets.lastIndexWhere(
            (open) => tokens.value[open] == opener || tokens.value[open] == 0);
        if (match < 0 || tokens.value[_brackets[match]] == 0) return;
        _at = start;
        _closeAll(match + 1);
        _at = start + 1;
        tokens.value[_brackets.removeLast()] =
            tokens.add(_close, start, _at, c);
        return;
      case 0x2c:
        type = _comma;
      case 0x3b:
        type = _semicolon;
      case 0x3a: // :
        type = next == 0x3d ? _walrus : _colon;
        if (type == _walrus) length = 2;
      case 0x2e: // .
        type = _dot;
        if (next == 0x2e && _code(start + 2) == 0x2e) {
          type = _ellipsis;
          length = 3;
        }
      case 0x3d: // =
        type = next == 0x3d ? _operator : _equals;
        if (next == 0x3d) length = 2;
      case 0x21 || 0x3c || 0x3e || 0x2a || 0x2f: // ! < > * /
        if (c == 0x2a) type = _star;
        if (next == c && c != 0x21) length = 2;
        if (_code(start + length) == 0x3d) {
          type = c == 0x21 || length == 1 && (c == 0x3c || c == 0x3e)
              ? _operator
              : _augmented;
          length++;
        }
      case 0x2d when next == 0x3e: // ->
        type = _arrow;
        length = 2;
      case 0x2b ||
            0x2d ||
            0x25 ||
            0x26 ||
            0x7c ||
            0x5e ||
            0x40: // + - % & | ^ @
        if (c == 0x7c) type = _bar;
        if (next == 0x3d) {
          type = _augmented;
          length = 2;
        }
    }
    _at = start + length;
    tokens.add(type, start, _at, c);
  }

  void _number() {
    void digits() {
      while (_isDigit(_code(_at)) || _code(_at) == 0x5f) {
        _at++;
      }
    }

    final next = _code(_at + 1) | 0x20;
    if (_code(_at) == 0x30 && (next == 0x78 || next == 0x6f || next == 0x62)) {
      _at += 2;
      while (_isHexDigit(_code(_at)) || _code(_at) == 0x5f) {
        _at++;
      }
      return;
    }
    digits();
    if (_code(_at) == 0x2e) {
      _at++;
      digits();
    }
    if (_code(_at) | 0x20 == 0x65) {
      final sign = _code(_at + 1) == 0x2b || _code(_at + 1) == 0x2d ? 1 : 0;
      if (_isDigit(_code(_at + 1 + sign))) {
        _at += 1 + sign;
        digits();
      }
    }
    if (_code(_at) | 0x20 == 0x6a) _at++;
  }

  /// Reads the string whose quotes start at the current position and whose
  /// prefix starts at [start].
  void _string(int start, {required bool raw}) {
    final quote = _code(_at);
    final triple = _code(_at + 1) == quote && _code(_at + 2) == quote;
    _at += triple ? 3 : 1;
    while (_at < text.length) {
      final c = text.codeUnitAt(_at);
      if (c == 0x5c) {
        _at += _code(_at + 1) == 0x0d && _code(_at + 2) == 0x0a ? 3 : 2;
        continue;
      }
      if (c == 0x0a && !triple) break;
      _at++;
      if (c == quote &&
          (!triple || _code(_at) == quote && _code(_at + 1) == quote)) {
        if (triple) _at += 2;
        break;
      }
    }
    if (_at > text.length) _at = text.length;
    tokens.add(_literal, start, _at);
  }

  /// Reads an f-string (or t-string) as an opening bracket, one more pair of
  /// brackets around each field, and a closing bracket.
  void _formatted(int start, {required bool raw}) {
    final quote = _code(_at);
    final triple = _code(_at + 1) == quote && _code(_at + 2) == quote;
    _at += triple ? 3 : 1;
    if (_brackets.length + 2 >= _maxBrackets) return;
    final depth = _brackets.length;
    _brackets.add(tokens.add(_open, start, _at, 0));
    final oneLine = known.contains(start);
    if (_formattedText(quote,
        triple: triple, raw: raw, spec: false, oneLine: oneLine)) {
      tokens.value[_brackets.removeLast()] = tokens.add(_close, _at, _at, 0);
    } else {
      _closeAll(depth);
      unclosed.add(start);
    }
  }

  /// Reads up to the closing quotes, or, in a format [spec], up to the `}`.
  /// Returns whether it got there.
  bool _formattedText(int quote,
      {required bool triple,
      required bool raw,
      required bool spec,
      required bool oneLine}) {
    while (_at < text.length) {
      final c = text.codeUnitAt(_at);
      if (c == quote &&
          (!triple || _code(_at + 1) == quote && _code(_at + 2) == quote)) {
        if (spec) return false;
        _at += triple ? 3 : 1;
        return true;
      }
      if (c == 0x0a && (!triple || oneLine && spec)) return false;
      if (c == 0x5c) {
        // `\{` is a backslash and a field; `\N{...}` is one character.
        if (!raw && _code(_at + 1) == 0x4e && _code(_at + 2) == 0x7b) {
          _at += 3;
          while (_isNamePart(_code(_at)) ||
              _code(_at) == 0x20 ||
              _code(_at) == 0x2d) {
            _at++;
          }
          if (_code(_at) == 0x7d) _at++;
        } else {
          final next = _code(_at + 1);
          _at += next == 0x7b || next == 0x7d ? 1 : 2;
        }
      } else if (c == 0x7b) {
        if (!spec && _code(_at + 1) == 0x7b) {
          _at += 2;
        } else if (!_field(quote, triple: triple, raw: raw, oneLine: oneLine)) {
          return false;
        }
      } else if (c == 0x7d && spec) {
        return true;
      } else {
        _at++;
      }
    }
    if (_at > text.length) _at = text.length;
    return false;
  }

  /// Reads `{expression!r:spec}`. Returns whether it was closed.
  bool _field(int quote,
      {required bool triple, required bool raw, required bool oneLine}) {
    if (_brackets.length + 2 >= _maxBrackets) return false;
    _at++;
    final open = tokens.add(_open, _at - 1, _at, 0);
    _brackets.add(open);
    final depth = _brackets.length;
    void close() =>
        tokens.value[_brackets.removeLast()] = tokens.add(_close, _at, _at, 0);

    while (_at < text.length) {
      final c = text.codeUnitAt(_at);
      if (c == 0x0a && oneLine) return false;
      if (oneLine && c == quote && !triple) {
        // Before Python 3.12 this had to be the end of the string, and in one
        // that is never closed properly it most likely is.
        return false;
      }
      if (_brackets.length == depth) {
        if (c == 0x7d) {
          close();
          _at++;
          return true;
        }
        final next = _code(_at + 1);
        if (c == 0x21 && next != 0x3d) {
          // !r
          _at++;
          while (_isNamePart(_code(_at)) || _code(_at) == 0x20) {
            _at++;
          }
          continue;
        }
        if (c == 0x3a) {
          close();
          _at++;
          if (_specs >= _maxSpecs) return false;
          _specs++;
          final closed = _formattedText(quote,
              triple: triple, raw: raw, spec: true, oneLine: oneLine);
          _specs--;
          if (!closed) return false;
          _at++;
          return true;
        }
      }
      _token(depth);
    }
    return false;
  }
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _isHexDigit(int c) =>
    _isDigit(c) || (c | 0x20) >= 0x61 && (c | 0x20) <= 0x66;

bool _isNamePart(int c) =>
    (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7a && c < 0x80 ||
    c == 0x5f ||
    _isDigit(c) ||
    c >= 0x80 && c != 0xa0 && c != 0xfeff;

enum _ScopeKind { module, function, classBody, comprehension, typeParameters }

class _Scope {
  _Scope(this.kind, this.parent, [this.owner]);

  final _ScopeKind kind;
  final _Scope? parent;

  /// The class whose body this is.
  final _Class? owner;
  final bindings = <int, _Bindings>{};
  final globals = <int>{};
  final nonlocals = <int>{};

  /// The modules that `from ... import *` was used on.
  final stars = <String>[];
}

/// A stretch of tokens, end excluded.
typedef _Range = (int, int);

class _Class {
  _Class(this.outer);

  _Scope outer;
  late final _Scope scope = _Scope(_ScopeKind.classBody, outer, this);
  final bases = <_Range>[];

  /// What methods assign to `self.name`.
  final attributes = <int, List<_Binding>>{};
  bool? isEnum;

  /// The one of [attributes] that tells what each name is, once known.
  final telling = <int, _Binding>{};
}

enum _BindingKind { def, classDef, type, module, from, parameter, value, other }

/// One place that gives a name a meaning.
class _Binding {
  _Binding(this.kind, this.offset, {this.scope});

  final _BindingKind kind;

  /// The name has this meaning from here on.
  final int offset;

  /// Where [value] and [annotation] are to be understood.
  final _Scope? scope;
  _Range? value;
  _Range? annotation;
  _Class? cls;
  String? module;

  /// For `from module import name as other`: the numbers of name and other.
  int imported = -1;
  int renamed = -1;
  bool isProperty = false;

  /// `self.name = value`.
  bool isAttribute = false;

  /// `name = None`, which says nothing about what the name is for.
  bool isNone = false;

  /// `name = wrap(name)`, which usually leaves the name what it was.
  bool wraps = false;
  bool busy = false;
  _Entity? entity;

  bool get isDeclaration => switch (kind) {
        _BindingKind.def ||
        _BindingKind.classDef ||
        _BindingKind.module ||
        _BindingKind.from =>
          true,
        _ => false,
      };
}

/// All meanings of one name in one scope.
class _Bindings {
  final _all = <_Binding>[];
  List<_Binding>? _telling;
  bool hasParameter = false;

  /// Whether there is a `def`, `class` or `import` of the name. Then that is
  /// what it stands for, also where something else is assigned to it.
  bool isDeclared = false;

  void add(_Binding binding) {
    _all.add(binding);
    if (binding.kind == _BindingKind.parameter) hasParameter = true;
    if (binding.isDeclaration) isDeclared = true;
    _telling = null;
  }

  /// The ones that say most about the name, in the order they take effect.
  List<_Binding> get telling {
    final known = _telling;
    if (known != null) return known;
    var kept = _all;
    if (kept.length > 1) {
      if (isDeclared && !hasParameter) {
        kept = kept.where((b) => b.isDeclaration).toList();
      }
      final some = kept.where((b) => !b.isNone).toList();
      if (some.isNotEmpty) kept = some;
      final others = kept.where((b) => !b.wraps).toList();
      if (others.isNotEmpty) kept = others;
      var sorted = true;
      for (var i = 1; i < kept.length && sorted; i++) {
        sorted = kept[i - 1].offset <= kept[i].offset;
      }
      if (!sorted) {
        // List.sort isn't stable.
        final order = {for (final (i, b) in kept.indexed) b: i};
        kept = kept.toList()
          ..sort((a, b) {
            final byOffset = a.offset.compareTo(b.offset);
            return byOffset != 0 ? byOffset : order[a]! - order[b]!;
          });
      }
    }
    return _telling = kept;
  }

  /// The last one that has taken effect at [offset].
  _Binding? before(int offset) {
    final all = telling;
    var low = 0;
    var high = all.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (all[middle].offset <= offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low == 0 ? null : all[low - 1];
  }
}

/// What a name turns out to be, and what is known about its members.
class _Entity {
  const _Entity(this.kind,
      {this.cls, this.module, this.builtin, this.library, this.held});

  final PythonNameKind kind;

  /// The class itself, or for a variable, the class it holds an instance of.
  final _Class? cls;
  final String? module;
  final String? builtin;

  /// Module and name in the standard library.
  final (String, String)? library;

  /// The function, type or module that a variable is another name for.
  final _Entity? held;

  _Entity get value => held ?? this;

  bool get isType => kind == PythonNameKind.type;
}

const _unknown = _Entity(PythonNameKind.unknown);
const _function = _Entity(PythonNameKind.function);
const _type = _Entity(PythonNameKind.type);
const _variable = _Entity(PythonNameKind.variable);
const _constant = _Entity(PythonNameKind.constant);

/// Imported, but nothing tells what it is. Not const, or it would be the same
/// object as [_unknown].
final _imported = _Entity(PythonNameKind.unknown);

/// Part of an expression: a name, or a member of [base].
class _Node {
  const _Node(this.token, [this.base]) : shape = _Shape.name;
  const _Node.of(this.shape, this.token, this.base);

  final _Shape shape;

  /// The name's token, or the opening bracket.
  final int token;
  final _Node? base;
}

enum _Shape { name, call, subscript, other }

const _otherNode = _Node.of(_Shape.other, -1, null);

enum _UseKind { name, attribute, declared, fixed, binding }

/// A name that needs an answer once the whole file has been read.
class _Use {
  const _Use(this.kind, this.token, this.scope,
      {this.called = false, this.base, this.binding});

  final _UseKind kind;
  final int token;
  final _Scope scope;
  final bool called;
  final _Node? base;
  final _Binding? binding;
}

const _enums = {'Enum', 'IntEnum', 'Flag', 'IntFlag', 'StrEnum'};

/// What returns a new type when called.
const _typeFactories = {
  'typing': {'NamedTuple', 'TypedDict', 'NewType'},
  'collections': {'namedtuple'},
  'enum': _enums,
  'dataclasses': {'make_dataclass'},
};

Map<String, PythonNameKind> _parseKinds(String listing) {
  final result = <String, PythonNameKind>{};
  var kind = PythonNameKind.unknown;
  for (final word in listing.split(' ')) {
    if (word.endsWith(':')) {
      kind = PythonNameKind.values.byName(word.substring(0, word.length - 1));
    } else {
      result[word] = kind;
    }
  }
  return result;
}

final _parsedModules = <String, Map<String, PythonNameKind>>{};
Map<String, PythonNameKind>? _moduleNames(String? module) {
  if (module == null) return null;
  final listing = pythonModules[module];
  if (listing == null || module == 'builtins') return null;
  return _parsedModules[module] ??= _parseKinds(listing);
}

final Map<String, PythonNameKind> _builtins =
    _parseKinds(pythonModules['builtins']!);
final Map<String, Set<String>> _builtinMethods = {
  for (final MapEntry(:key, :value) in pythonBuiltinMethods.entries)
    key: value.split(' ').toSet(),
};

class _Analyzer {
  _Analyzer(this.tokens)
      : _types = tokens.type,
        _values = tokens.value;

  final _Tokens tokens;
  final List<int> _types;
  final List<int> _values;

  final _uses = <_Use>[];
  final _nonlocals = <(_Scope, int, _Binding)>[];

  /// The names that are called somewhere, by number.
  final _called = <int>{};

  /// Every module path that is imported, and the ones it is inside.
  final _importedPaths = <String>{};

  int _at = 0;
  int _depth = 0;

  /// How many statements there are around the current one.
  int _nesting = 0;

  late final int _matchWord = tokens.numberOf('match');
  late final int _case = tokens.numberOf('case');
  late final int _typeWord = tokens.numberOf('type');
  late final int _underscore = tokens.numberOf('_');

  PythonNames run() {
    final module = _Scope(_ScopeKind.module, null);
    while (_types[_at] != _end) {
      _statement(module);
    }
    for (final (scope, name, binding) in _nonlocals) {
      _Scope? holder = scope;
      while (holder!.parent != null &&
          (holder.kind != _ScopeKind.function ||
              !holder.bindings.containsKey(name))) {
        holder = holder.parent;
      }
      (holder.bindings[name] ??= _Bindings()).add(binding);
    }

    final answers = Uint8List(_types.length);
    for (final use in _uses) {
      final entity = switch (use.kind) {
        _UseKind.name =>
          _resolve(use.scope, _values[use.token], tokens.start[use.token]),
        _UseKind.declared =>
          _resolve(use.scope, _values[use.token], tokens.text.length),
        _UseKind.attribute => _attribute(
            _evaluate(use.base!, use.scope), _values[use.token], use.called),
        _UseKind.fixed => null,
        _UseKind.binding => use.binding!.wraps ||
                !use.binding!.isDeclaration &&
                    _isDeclared(use.scope, _values[use.token])
            ? _resolve(use.scope, _values[use.token], use.binding!.offset)
            : _entity(use.binding!, _values[use.token]),
      };
      // One more than the kind, to tell unknown names from other tokens.
      answers[use.token] = 1 +
          (entity?.kind ??
                  (use.called
                      ? PythonNameKind.argument
                      : PythonNameKind.module))
              .index;
    }

    final starts = <int>[];
    final ends = <int>[];
    final kinds = <PythonNameKind>[];
    for (var i = 0; i < answers.length; i++) {
      if (answers[i] == 0) continue;
      starts.add(tokens.start[i]);
      ends.add(tokens.end[i]);
      kinds.add(PythonNameKind.values[answers[i] - 1]);
    }
    return PythonNames(starts, ends, kinds);
  }

  // Finding things in a stretch of tokens, without looking inside brackets.

  bool _isName(int i) => _types[i] == _name && _values[i] >= _keywords.length;

  bool _isWord(int i, int id) => _types[i] == _name && _values[i] == id;

  /// The token after token [i], or after the brackets that open there.
  int _next(int i) => _types[i] == _open ? _values[i] + 1 : i + 1;

  /// The `:` that ends the parameters of the `lambda` at [i].
  int _lambdaColon(int i, int end) {
    var lambdas = 0;
    for (; i < end; i = _next(i)) {
      if (_isWord(i, _kLambda)) lambdas++;
      if (_types[i] == _colon && --lambdas == 0) return i;
    }
    return end;
  }

  /// The first token of [type] (and with this [id], if given), or [end].
  int _find(int type, int i, int end, [int id = -1]) {
    while (i < end) {
      if (_types[i] == type && (id < 0 || _values[i] == id)) return i;
      i = _isWord(i, _kLambda) ? _lambdaColon(i, end) + 1 : _next(i);
    }
    return end;
  }

  /// The parts of a stretch between tokens of [type]; the last may be empty.
  List<_Range> _split(int type, int i, int end) {
    final parts = <_Range>[];
    while (true) {
      final at = _find(type, i, end);
      if (at > i || at < end) parts.add((i, at));
      if (at >= end) return parts;
      i = at + 1;
    }
  }

  /// The end of the statement at [i].
  int _statementEnd(int i) {
    while (true) {
      switch (_types[i]) {
        case _newline || _semicolon || _end || _indent || _dedent:
          return i;
      }
      i = _next(i);
    }
  }

  /// Without the brackets around a whole stretch, if it has any that change
  /// nothing.
  _Range _unwrap(int i, int end) {
    while (end - i > 2 &&
        _types[i] == _open &&
        _values[i] == end - 1 &&
        tokens.text.codeUnitAt(tokens.start[i]) == 0x28 &&
        !tokens.comprehensions.contains(i) &&
        _find(_comma, i + 1, end - 1) == end - 1) {
      i++;
      end--;
    }
    return (i, end);
  }

  // Statements.

  void _bind(_Scope scope, int name, _Binding binding) {
    if (scope.globals.contains(name)) {
      while (scope.parent != null) {
        scope = scope.parent!;
      }
    } else if (scope.nonlocals.contains(name)) {
      _nonlocals.add((scope.parent ?? scope, name, binding));
      return;
    }
    (scope.bindings[name] ??= _Bindings()).add(binding);
  }

  void _store(_Scope scope, int token, _Binding binding) {
    _bind(scope, _values[token], binding);
    _uses.add(_Use(_UseKind.binding, token, scope, binding: binding));
  }

  bool _isDeclared(_Scope scope, int name) {
    final bindings = scope.bindings[name];
    return bindings != null && bindings.isDeclared && !bindings.hasParameter;
  }

  void _module(int token, _Scope scope) =>
      _uses.add(_Use(_UseKind.fixed, token, scope));

  int _endOffset(int end) => tokens.end[end - 1];

  void _block(_Scope scope) {
    // At the indent.
    _at++;
    while (_types[_at] != _dedent && _types[_at] != _end) {
      _statement(scope);
    }
    if (_types[_at] == _dedent) _at++;
  }

  /// What follows the header of a compound statement, which ends at [_at]:
  /// more on the same line, or an indented block.
  void _body(_Scope scope) {
    if (_types[_at] == _colon) _at++;
    while (_types[_at] != _newline &&
        _types[_at] != _end &&
        _types[_at] != _indent &&
        _types[_at] != _dedent) {
      _statement(scope);
    }
    if (_types[_at] == _newline) _at++;
    if (_types[_at] == _indent) _block(scope);
  }

  void _statement(_Scope scope) {
    if (_nesting >= _maxBrackets) {
      if (_types[_at] != _end) _at++;
      return;
    }
    _nesting++;
    _readStatement(scope);
    _nesting--;
  }

  void _readStatement(_Scope scope) {
    switch (_types[_at]) {
      case _newline || _semicolon || _dedent:
        _at++;
        return;
      case _indent:
        _block(scope);
        return;
      case _end:
        return;
    }
    final start = _at;
    if (_types[start] == _operator &&
        _values[start] == 0x40 &&
        _find(_equals, start, _statementEnd(start)) == _statementEnd(start)) {
      _decorated(scope);
      return;
    }
    final word = _types[start] == _name ? _values[start] : -1;
    if (word == _kDef || word == _kAsync && _isWord(start + 1, _kDef)) {
      _definition(scope, const []);
    } else if (word == _kClass) {
      _classDefinition(scope);
    } else if (word == _kFor || word == _kAsync && _isWord(start + 1, _kFor)) {
      final at = word == _kFor ? start + 1 : start + 2;
      final colon = _header(start);
      final wordIn = _find(_name, at, colon, _kIn);
      _target(at, wordIn, scope,
          () => _Binding(_BindingKind.other, tokens.start[colon]));
      _walk(wordIn, colon, scope);
      _body(scope);
    } else if (word == _kWith ||
        word == _kAsync && _isWord(start + 1, _kWith)) {
      _with(word == _kWith ? start + 1 : start + 2, scope);
    } else if (word == _kExcept) {
      final colon = _header(start);
      final wordAs = _find(_name, start, colon, _kAs);
      _walk(start + 1, wordAs, scope);
      if (wordAs + 1 < colon && _isName(wordAs + 1)) {
        _store(scope, wordAs + 1,
            _Binding(_BindingKind.other, tokens.start[wordAs + 1]));
      }
      _body(scope);
    } else if (word == _kImport) {
      _import(scope);
    } else if (word == _kFrom) {
      _fromImport(scope);
    } else if (word == _kGlobal || word == _kNonlocal) {
      _at = _statementEnd(start);
      final names = word == _kGlobal ? scope.globals : scope.nonlocals;
      for (var i = start + 1; i < _at; i++) {
        if (!_isName(i)) continue;
        names.add(_values[i]);
        _uses.add(_Use(_UseKind.declared, i, scope));
      }
    } else if (_blockWords.contains(word)) {
      final colon = _header(start);
      _walk(start + 1, colon, scope);
      _body(scope);
    } else if (word == _matchWord && _isMatch(start)) {
      _match(scope);
    } else if (word == _typeWord &&
        _isName(start + 1) &&
        (_types[start + 2] == _equals || _types[start + 2] == _open)) {
      _typeAlias(scope);
    } else {
      _simple(scope);
    }
  }

  static final Set<int> _blockWords = {
    for (final word in ['if', 'elif', 'else', 'while', 'try', 'finally'])
      _ids[word]!,
  };

  /// Moves to the `:` that ends the header starting at [i], or, if it is
  /// missing, to the end of the statement. Returns that position.
  int _header(int i) => _at = _find(_colon, i, _statementEnd(i));

  void _decorated(_Scope scope) {
    final decorators = <_Range>[];
    while (_types[_at] == _operator && _values[_at] == 0x40) {
      final end = _statementEnd(_at);
      decorators.add((_at + 1, end));
      _walk(_at + 1, end, scope, decorator: true);
      _at = end;
      while (_types[_at] == _newline) {
        _at++;
      }
    }
    if (_isWord(_at, _kDef) ||
        _isWord(_at, _kAsync) && _isWord(_at + 1, _kDef)) {
      _definition(scope, decorators);
    } else {
      _statement(scope);
    }
  }

  /// The last name of a stretch that is only `name` or `name.name`, or null.
  String? _dottedEnd(_Range range, {bool single = false}) {
    final (i, end) = _unwrap(range.$1, range.$2);
    final node = _parse(i, end);
    if (node == null || node.shape != _Shape.name) return null;
    if (single && node.base != null) return null;
    return tokens.names[_values[node.token]];
  }

  static const _propertyDecorators = {
    'property', 'cached_property', 'setter', 'getter', 'deleter', //
  };

  void _definition(_Scope scope, List<_Range> decorators) {
    final start = _isWord(_at, _kAsync) ? _at + 1 : _at;
    final colon = _header(start);
    var i = start + 1;
    if (_isName(i)) {
      _store(
          scope,
          i,
          _Binding(_BindingKind.def, tokens.start[colon])
            ..isProperty = decorators
                .any((d) => _propertyDecorators.contains(_dottedEnd(d))));
      i++;
    }
    final outer = scope;
    if (_isOpen(i, 0x5b)) {
      scope = _typeParameters(i, scope);
      i = _next(i);
    }
    final function = _Scope(_ScopeKind.function, scope);
    if (_isOpen(i, 0x28) && i < colon) {
      final isStatic =
          decorators.any((d) => _dottedEnd(d, single: true) == 'staticmethod');
      _parameters(i + 1, _values[i], function, scope, outer,
          isStatic ? null : outer.owner);
      i = _next(i);
    }
    _walk(i, colon, scope);
    _body(function);
  }

  bool _isOpen(int i, int character) =>
      _types[i] == _open &&
      tokens.text.codeUnitAt(tokens.start[i]) == character;

  /// Reads a parameter list. [owner] is the class that the first one, `self`,
  /// is an instance of.
  void _parameters(int i, int end, _Scope function, _Scope annotations,
      _Scope defaults, _Class? owner) {
    for (final (index, (start, stop)) in _split(_comma, i, end).indexed) {
      final starred = start < stop && _types[start] == _star;
      final at = starred ? start + 1 : start;
      if (at >= stop) continue;
      final equals = _find(_equals, at, stop);
      final colon = _find(_colon, at, equals);
      if (_isName(at)) {
        final binding = _Binding(_BindingKind.parameter, 0, scope: annotations);
        if (index == 0 && !starred) binding.cls = owner;
        if (colon < equals && !starred) {
          binding.annotation = (colon + 1, equals);
        }
        _store(function, at, binding);
      }
      _walk(colon, equals, annotations);
      _walk(equals, stop, defaults);
    }
  }

  _Scope _typeParameters(int open, _Scope scope) {
    final inner = _Scope(_ScopeKind.typeParameters, scope);
    for (final (start, stop) in _split(_comma, open + 1, _values[open])) {
      final at = start < stop && _types[start] == _star ? start + 1 : start;
      if (at < stop && _isName(at)) {
        _store(inner, at, _Binding(_BindingKind.type, 0));
        _walk(at + 1, stop, inner);
      }
    }
    return inner;
  }

  void _classDefinition(_Scope scope) {
    var i = _at + 1;
    final colon = _header(_at);
    final cls = _Class(scope);
    if (_isName(i)) {
      _store(scope, i,
          _Binding(_BindingKind.classDef, tokens.start[colon])..cls = cls);
      i++;
    }
    if (_isOpen(i, 0x5b)) {
      scope = cls.outer = _typeParameters(i, scope);
      i = _next(i);
    }
    if (_isOpen(i, 0x28) && i < colon) {
      for (final (start, stop) in _split(_comma, i + 1, _values[i])) {
        if (start < stop &&
            _types[start] != _star &&
            _types[start + 1] != _equals) {
          cls.bases.add((start, stop));
        }
      }
      _arguments(i, scope);
      i = _next(i);
    }
    _walk(i, colon, scope);
    _body(cls.scope);
  }

  void _with(int i, _Scope scope) {
    var end = _header(i);
    final next = i < end ? _next(i) : end;
    if (next == end &&
        _isOpen(i, 0x28) &&
        _find(_name, i + 1, end - 1, _kAs) < end - 1) {
      i++;
      end--;
    }
    for (final (start, stop) in _split(_comma, i, end)) {
      final wordAs = _find(_name, start, stop, _kAs);
      _walk(start, wordAs, scope);
      if (wordAs + 1 < stop) {
        _target(wordAs + 1, stop, scope,
            () => _Binding(_BindingKind.other, _endOffset(stop)));
      }
    }
    _body(scope);
  }

  void _import(_Scope scope) {
    final start = _at + 1;
    _at = _statementEnd(_at);
    for (final (from, to) in _split(_comma, start, _at)) {
      final wordAs = _find(_name, from, to, _kAs);
      final parts = <String>[];
      var first = -1;
      for (var i = from; i < wordAs; i++) {
        if (!_isName(i)) continue;
        if (first < 0) first = i;
        _module(i, scope);
        parts.add(tokens.names[_values[i]]);
        _importedPaths.add(parts.join('.'));
      }
      if (first < 0) continue;
      final renamed = wordAs + 1 < to && _isName(wordAs + 1);
      if (renamed) _module(wordAs + 1, scope);
      _bind(
          scope,
          _values[renamed ? wordAs + 1 : first],
          _Binding(_BindingKind.module, _endOffset(to))
            ..module = renamed ? parts.join('.') : parts.first);
    }
  }

  void _fromImport(_Scope scope) {
    final start = _at + 1;
    final end = _at = _statementEnd(_at);
    final word = _find(_name, start, end, _kImport);
    final parts = <String>[];
    var relative = false;
    for (var i = start; i < word; i++) {
      if (_isName(i)) {
        _module(i, scope);
        parts.add(tokens.names[_values[i]]);
      } else if (parts.isEmpty) {
        relative = true;
      }
    }
    if (word >= end) return;
    final module = relative || parts.isEmpty ? null : parts.join('.');
    var i = word + 1;
    var last = end;
    if (_isOpen(i, 0x28)) {
      last = _values[i];
      i++;
    }
    for (final (from, to) in _split(_comma, i, last)) {
      if (from >= to) continue;
      if (_types[from] == _star) {
        // Nothing is known about other modules.
        if (_moduleNames(module) != null && !scope.stars.contains(module)) {
          scope.stars.add(module!);
        }
        continue;
      }
      if (!_isName(from)) continue;
      final renamed =
          from + 2 < to && _isWord(from + 1, _kAs) && _isName(from + 2);
      final name = renamed ? from + 2 : from;
      final binding = _Binding(_BindingKind.from, _endOffset(to))
        ..module = module
        ..imported = _values[from]
        ..renamed = _values[name];
      if (renamed) {
        _uses.add(_Use(_UseKind.binding, from, scope, binding: binding));
      }
      _store(scope, name, binding);
    }
  }

  void _typeAlias(_Scope scope) {
    final name = _at + 1;
    final end = _at = _statementEnd(_at);
    _store(scope, name, _Binding(_BindingKind.type, _endOffset(end)));
    var i = name + 1;
    if (_isOpen(i, 0x5b)) {
      scope = _typeParameters(i, scope);
      i = _next(i);
    }
    _walk(i, end, scope);
  }

  /// `match` is also an ordinary name, so look at what comes after it.
  bool _isMatch(int start) {
    final end = _statementEnd(start);
    final colon = _find(_colon, start, end);
    if (colon <= start + 1 || colon + 1 != end || _types[end] != _newline) {
      return false;
    }
    if (_types[end + 1] == _indent && _isWord(end + 2, _case)) return true;
    // Its first `case` may still have to be typed.
    final next = _types[start + 1];
    return next == _literal || next == _name;
  }

  void _match(_Scope scope) {
    final start = _at;
    _walk(start + 1, _header(start), scope);
    _at++;
    if (_types[_at] == _newline) _at++;
    if (_types[_at] != _indent) return;
    _at++;
    while (_types[_at] != _dedent && _types[_at] != _end) {
      final i = _at;
      final end = _statementEnd(i);
      if (_isWord(i, _case) && _find(_colon, i + 1, end) < end) {
        final colon = _header(i + 1);
        final guard = _find(_name, i + 1, colon, _kIf);
        _pattern(i + 1, guard, scope);
        _walk(guard, colon, scope);
        _body(scope);
      } else {
        _statement(scope);
      }
    }
    if (_types[_at] == _dedent) _at++;
  }

  void _pattern(int i, int end, _Scope scope) {
    if (i >= end || ++_depth > _maxBrackets) {
      if (i < end) _depth--;
      return;
    }
    void capture(int token) {
      if (token >= end || !_isName(token)) return;
      final binding = _Binding(_BindingKind.other, tokens.start[token]);
      if (_values[token] == _underscore) {
        // Matches anything, without giving it a name.
        _uses.add(_Use(
            _UseKind.binding, token, _Scope(_ScopeKind.comprehension, null),
            binding: binding));
      } else {
        _store(scope, token, binding);
      }
    }

    void each(int type, int from, int to) {
      for (final (start, stop) in _split(type, from, to)) {
        _pattern(start, stop, scope);
      }
    }

    if (_find(_comma, i, end) < end) {
      each(_comma, i, end);
    } else if (_find(_name, i, end, _kAs) case final word when word < end) {
      _pattern(i, word, scope);
      capture(word + 1);
    } else if (_find(_bar, i, end) < end) {
      each(_bar, i, end);
    } else if (_types[i] == _star) {
      capture(i + 1);
    } else if (_types[i] == _open) {
      final close = _values[i];
      if (_isOpen(i, 0x7b)) {
        for (final (start, stop) in _split(_comma, i + 1, close)) {
          final colon = _find(_colon, start, stop);
          if (start < stop && _types[start] == _star) {
            capture(start + 1);
          } else {
            _walk(start, colon, scope);
            _pattern(colon + 1, stop, scope);
          }
        }
      } else {
        _pattern(i + 1, close, scope);
      }
    } else if (_isName(i)) {
      if (i + 1 == end) {
        capture(i);
      } else {
        var open = i;
        while (open < end && _types[open] != _open) {
          open++;
        }
        _walk(i, open, scope);
        if (open < end) {
          for (final (start, stop) in _split(_comma, open + 1, _values[open])) {
            final named = start + 1 < stop && _types[start + 1] == _equals;
            _pattern(named ? start + 2 : start, stop, scope);
          }
        }
      }
    } else {
      _walk(i, end, scope);
    }
    _depth--;
  }

  /// An assignment, or a statement that only uses names.
  void _simple(_Scope scope) {
    final start = _at;
    final end = _at = _statementEnd(start);
    if (end == start) return;
    final offset = _endOffset(end);

    final augmented = _find(_augmented, start, end);
    if (augmented < end) {
      _target(
          start, augmented, scope, () => _Binding(_BindingKind.other, offset));
      _walk(augmented, end, scope);
      return;
    }
    final equals = _find(_equals, start, end);
    final colon = _find(_colon, start, equals);
    if (equals == end && colon == end) {
      _walk(start, end, scope);
      return;
    }

    var last = equals;
    if (equals < end) {
      for (var next = equals; next < end;) {
        last = next;
        next = _find(_equals, next + 1, end);
      }
    }
    _Binding make(int from, int to) {
      final binding = _Binding(_BindingKind.value, offset, scope: scope);
      if (last < end) {
        final (i, stop) = _unwrap(last + 1, end);
        binding
          ..value = (i, stop)
          ..isNone = stop == i + 1 && _isWord(i, _kNone)
          ..wraps = to == from + 1 && _isPassedTo(_values[from], i, stop);
      }
      if (colon < equals) binding.annotation = (colon + 1, equals);
      return binding;
    }

    if (colon < equals) {
      _target(start, colon, scope, () => make(start, colon));
      _walk(colon, equals, scope);
    } else {
      var from = start;
      while (from <= last) {
        final to = _find(_equals, from, end);
        final (i, stop) = _unwrap(from, to);
        _target(i, stop, scope, () => make(i, stop));
        from = to + 1;
      }
    }
    if (last < end) _walk(last + 1, end, scope);
  }

  /// Whether the stretch is one call, with [name] itself as an argument.
  bool _isPassedTo(int name, int i, int end) {
    if (end - i < 4 || _types[end - 1] != _close) return false;
    final node = _parse(i, end);
    if (node == null || node.shape != _Shape.call) return false;
    for (var at = node.token + 1; at < end - 1; at = _next(at)) {
      if (_types[at] == _name &&
          _values[at] == name &&
          (_types[at - 1] == _comma || at - 1 == node.token) &&
          (_types[at + 1] == _comma || at + 1 == end - 1)) {
        return !tokens.comprehensions.contains(node.token);
      }
    }
    return false;
  }

  /// What is assigned to. Only a target that is a single name gets what
  /// [make] returns as is; `a, b = ...` says nothing about either.
  void _target(int i, int end, _Scope scope, _Binding Function() make) {
    if (i >= end) return;
    if (++_depth > _maxBrackets) {
      _depth--;
      return;
    }
    if (_find(_comma, i, end) < end) {
      final offset = make().offset;
      for (final (start, stop) in _split(_comma, i, end)) {
        _target(start, stop, scope, () => _Binding(_BindingKind.other, offset));
      }
    } else if (_types[i] == _star) {
      _target(i + 1, end, scope, make);
    } else if (_types[i] == _open &&
        _values[i] == end - 1 &&
        !_isOpen(i, 0x7b) &&
        tokens.text.codeUnitAt(tokens.start[i]) != 0x66) {
      final offset = make().offset;
      final list = _isOpen(i, 0x5b);
      _target(i + 1, end - 1, scope,
          list ? () => _Binding(_BindingKind.other, offset) : make);
    } else if (i + 1 == end && _isName(i)) {
      _store(scope, i, make());
    } else {
      if (i + 3 == end &&
          _isName(i) &&
          _types[i + 1] == _dot &&
          _isName(i + 2)) {
        _storeAttribute(i, scope, make);
      }
      _walk(i, end, scope);
    }
    _depth--;
  }

  /// `self.name = value` in a method makes name a member of the class.
  void _storeAttribute(int i, _Scope scope, _Binding Function() make) {
    _Scope? function = scope;
    while (function != null && function.kind == _ScopeKind.comprehension) {
      function = function.parent;
    }
    for (final binding
        in function?.bindings[_values[i]]?._all ?? const <_Binding>[]) {
      // Parameters come before anything in the body.
      if (binding.kind != _BindingKind.parameter) return;
      final cls = binding.cls;
      if (cls != null) {
        (cls.attributes[_values[i + 2]] ??= []).add(make()
          ..wraps = false
          ..isAttribute = true);
        return;
      }
    }
  }

  // Expressions.

  /// Notes every name that is used in a stretch of tokens.
  void _walk(int i, int end, _Scope scope,
      {bool decorator = false, bool arguments = false}) {
    if (i >= end || ++_depth > _maxBrackets) {
      if (i < end) _depth--;
      return;
    }
    final start = i;
    while (i < end) {
      final type = _types[i];
      if (type == _name) {
        final word = _values[i];
        if (word == _kLambda) {
          i = _lambda(i, end, scope);
          continue;
        }
        if (word < _keywords.length) {
          i++;
          // None.__class__
          if (_types[i] == _dot) {
            i = _trailers(i, end, scope, _otherNode, decorator);
          }
          continue;
        }
        if (_types[i + 1] == _walrus && i + 1 < end) {
          var holder = scope;
          while (holder.kind == _ScopeKind.comprehension) {
            holder = holder.parent!;
          }
          _store(holder, i, _Binding(_BindingKind.other, tokens.end[i]));
          i += 2;
          continue;
        }
        if (arguments &&
            i + 1 < end &&
            _types[i + 1] == _equals &&
            (i == start || _types[i - 1] == _comma)) {
          _uses.add(_Use(_UseKind.fixed, i, scope, called: true));
          i += 2;
          continue;
        }
        final called =
            _isOpen(i + 1, 0x28) && i + 1 < end || decorator && i + 1 == end;
        if (called) _called.add(word);
        _uses.add(_Use(_UseKind.name, i, scope, called: called));
        i = _trailers(i + 1, end, scope, _Node(i), decorator);
      } else if (type == _open) {
        _brackets(i, scope);
        final close = _values[i];
        _Node node = _otherNode;
        if (close + 1 < end && _types[close + 1] == _dot) {
          final (from, to) = _unwrap(i, close + 1);
          if (from > i) node = _parse(from, to) ?? _otherNode;
        }
        i = _trailers(close + 1, end, scope, node, decorator);
      } else if (type == _literal) {
        i = _trailers(i + 1, end, scope, _otherNode, decorator);
      } else {
        i++;
      }
    }
    _depth--;
  }

  /// Notes the names in the `.name`, `(...)` and `[...]` that follow [node].
  int _trailers(int i, int end, _Scope scope, _Node node, bool decorator) {
    while (i < end) {
      if (_types[i] == _dot) {
        if (i + 1 >= end || !_isName(i + 1)) return i + 1;
        final called =
            i + 2 < end && _isOpen(i + 2, 0x28) || decorator && i + 2 == end;
        _uses.add(
            _Use(_UseKind.attribute, i + 1, scope, called: called, base: node));
        node = _Node(i + 1, node);
        i += 2;
      } else if (_isOpen(i, 0x28)) {
        _arguments(i, scope);
        node = _otherNode;
        i = _next(i);
      } else if (_isOpen(i, 0x5b)) {
        _brackets(i, scope);
        node = _otherNode;
        i = _next(i);
      } else {
        break;
      }
    }
    return i;
  }

  void _arguments(int open, _Scope scope) {
    if (tokens.comprehensions.contains(open)) {
      _brackets(open, scope);
    } else {
      _walk(open + 1, _values[open], scope, arguments: true);
    }
  }

  void _brackets(int open, _Scope scope) {
    final end = _values[open];
    if (!tokens.comprehensions.contains(open)) {
      _walk(open + 1, end, scope);
      return;
    }
    final inner = _Scope(_ScopeKind.comprehension, scope);
    var i = _find(_name, open + 1, end, _kFor);
    _walk(open + 1, i, inner);
    for (var first = true; i < end; first = false) {
      final next = _find(_name, i + 1, end, _kFor);
      final wordIn = _find(_name, i + 1, next, _kIn);
      final test = _find(_name, wordIn, next, _kIf);
      _target(i + 1, wordIn, inner, () => _Binding(_BindingKind.other, 0));
      _walk(wordIn, test, first ? scope : inner);
      _walk(test, next, inner);
      i = next;
    }
  }

  /// Returns where the lambda ends.
  int _lambda(int i, int end, _Scope scope) {
    final colon = _lambdaColon(i, end);
    final function = _Scope(_ScopeKind.function, scope);
    _parameters(i + 1, colon, function, scope, scope, null);
    var stop = colon + 1;
    while (stop < end &&
        _types[stop] != _comma &&
        _types[stop] != _colon &&
        !_isWord(stop, _kFor)) {
      stop =
          _isWord(stop, _kLambda) ? _lambdaColon(stop, end) + 1 : _next(stop);
    }
    if (stop > end) stop = end;
    _walk(colon + 1, stop, function);
    return stop > i ? stop : i + 1;
  }

  /// The stretch as a [_Node], if that is all it is: a name with members,
  /// calls and subscripts. Null for any other expression.
  _Node? _parse(int i, int end) {
    if (i >= end || !_isName(i)) return null;
    var node = _Node(i);
    i++;
    while (i < end) {
      if (_types[i] == _dot && i + 1 < end && _isName(i + 1)) {
        node = _Node(i + 1, node);
        i += 2;
      } else if (_isOpen(i, 0x28)) {
        node = _Node.of(_Shape.call, i, node);
        i = _next(i);
      } else if (_isOpen(i, 0x5b)) {
        node = _Node.of(_Shape.subscript, i, node);
        i = _next(i);
      } else {
        return null;
      }
    }
    return node;
  }

  // Looking names up.

  _Entity _resolve(_Scope from, int name, int offset) {
    // Code in a function runs later, when everything outside it is defined.
    var immediate = true;
    var own = true;
    _Binding? fallback;
    _Scope? at = from;
    while (at != null) {
      var scope = at;
      if (scope.globals.contains(name)) {
        while (scope.parent != null) {
          immediate = immediate && scope.kind != _ScopeKind.function;
          scope = scope.parent!;
        }
      }
      if (scope.kind != _ScopeKind.classBody || own) {
        final bindings = scope.bindings[name];
        if (bindings != null) {
          final binding =
              immediate ? bindings.before(offset) : bindings.telling.last;
          if (binding != null) return _entity(binding, name);
          final first = bindings.telling.first;
          if (scope.kind != _ScopeKind.classBody &&
              scope.kind != _ScopeKind.module) {
            return _entity(first, name);
          }
          fallback ??= first;
        }
      }
      for (final module in scope.stars) {
        final text = tokens.names[name];
        final kind = _moduleNames(module)?[text];
        if (kind != null) return _fromLibrary(module, text, kind);
      }
      immediate = immediate && scope.kind != _ScopeKind.function;
      own = own && scope.kind == _ScopeKind.typeParameters;
      at = scope.parent;
    }
    final text = tokens.names[name];
    final kind = _builtins[text];
    if (kind == null) {
      return fallback == null ? _unknown : _entity(fallback, name);
    }
    return _Entity(kind == PythonNameKind.alias ? PythonNameKind.type : kind,
        builtin: text);
  }

  _Entity _fromLibrary(String module, String name, PythonNameKind kind) {
    switch (kind) {
      case PythonNameKind.module:
        return _Entity(kind, module: '$module.$name');
      case PythonNameKind.alias:
        return _Entity(PythonNameKind.type, library: (module, name));
      case PythonNameKind.variable:
        if (_isCapitals(name)) return _constant;
        // `from os import path`
        final path = '$module.$name';
        if (_moduleNames(path) != null) {
          return _Entity(kind,
              held: _Entity(PythonNameKind.module, module: path));
        }
        return _variable;
      default:
        return _Entity(kind, library: (module, name));
    }
  }

  _Entity _entity(_Binding binding, int name) {
    final known = binding.entity;
    if (known != null) return known;
    if (binding.busy || _depth > _maxBrackets) return _variable;
    binding.busy = true;
    _depth++;
    final entity = _work(binding, name);
    _depth--;
    binding.busy = false;
    return binding.entity = entity;
  }

  _Entity _work(_Binding binding, int id) {
    final name = tokens.names[id];
    switch (binding.kind) {
      case _BindingKind.def:
        return binding.isProperty ? _variable : _function;
      case _BindingKind.classDef:
        return _Entity(PythonNameKind.type, cls: binding.cls);
      case _BindingKind.type:
        return _type;
      case _BindingKind.module:
        return _Entity(PythonNameKind.module, module: binding.module);
      case _BindingKind.from:
        final module = binding.module;
        final imported = tokens.names[binding.imported];
        final kind = _moduleNames(module)?[imported];
        if (kind != null) return _fromLibrary(module!, imported, kind);
        final path = '$module.$imported';
        if (module != null &&
            (_moduleNames(path) != null || _importedPaths.contains(path))) {
          return _Entity(PythonNameKind.module, module: path);
        }
        final entity =
            _byConvention(imported, _called.contains(binding.renamed));
        return identical(entity, _unknown) ? _imported : entity;
      case _BindingKind.parameter:
        return _Entity(PythonNameKind.variable,
            cls: binding.cls ?? _annotated(binding));
      case _BindingKind.other:
        return _isCapitals(name) ? _constant : _variable;
      case _BindingKind.value:
        final scope = binding.scope;
        if (scope != null &&
            scope.kind == _ScopeKind.classBody &&
            !name.startsWith('__') &&
            _isEnum(scope.owner!)) {
          return _constant;
        }
        var entity = _variable;
        final annotation = binding.annotation;
        if (annotation != null) {
          if (_dottedEnd(annotation) == 'TypeAlias') return _type;
          if (_isFinal(annotation)) return _constant;
        }
        if (binding.value case (final i, final end)) {
          entity = _assigned(i, end, binding.scope!);
        }
        if (entity.kind == PythonNameKind.variable && annotation != null) {
          entity = _Entity(entity.kind, cls: _annotated(binding));
        }
        // Another name for a type is a type too, but only if that is all the
        // name is for.
        if (entity.kind == PythonNameKind.function ||
            entity.kind == PythonNameKind.module ||
            entity.isType &&
                (binding.isAttribute ||
                    scope!.kind == _ScopeKind.classBody ||
                    (scope.bindings[id]?.hasParameter ?? false))) {
          entity = _Entity(PythonNameKind.variable, held: entity);
        }
        if (entity.kind == PythonNameKind.variable && _isCapitals(name)) {
          return _Entity(PythonNameKind.constant,
              cls: entity.cls, held: entity.held);
        }
        return entity;
    }
  }

  /// `Final` or `Final[int]`.
  bool _isFinal(_Range annotation) {
    var node = _parse(annotation.$1, annotation.$2);
    if (node?.shape == _Shape.subscript) node = node!.base;
    return node?.shape == _Shape.name &&
        tokens.names[_values[node!.token]] == 'Final';
  }

  _Class? _annotated(_Binding binding) {
    final annotation = binding.annotation;
    if (annotation == null) return null;
    final (i, end) = _unwrap(annotation.$1, annotation.$2);
    final node = _parse(i, end);
    if (node == null || node.shape != _Shape.name) return null;
    final entity = _evaluate(node, binding.scope!);
    return entity.isType ? entity.cls : null;
  }

  /// What `name = value` makes of name.
  _Entity _assigned(int i, int end, _Scope scope) {
    if (i < end && _isWord(i, _kLambda)) {
      return _find(_comma, i, end) < end ? _variable : _function;
    }
    final node = _parse(i, end);
    if (node == null) return _variable;
    switch (node.shape) {
      case _Shape.name:
        final entity = _evaluate(node, scope);
        return switch (entity.kind) {
          PythonNameKind.function ||
          PythonNameKind.type ||
          PythonNameKind.module =>
            entity,
          _ => _Entity(PythonNameKind.variable, cls: entity.cls),
        };
      case _Shape.call:
        final entity = _evaluate(node.base!, scope);
        if (entity.library case (final module, final name)
            when _typeFactories[module]?.contains(name) ?? false) {
          return _type;
        }
        if (entity.builtin == 'type') return _type;
        return entity.isType
            ? _Entity(PythonNameKind.variable, cls: entity.cls)
            : _variable;
      case _Shape.subscript:
        return _isTypeSubscript(node, scope) ? _type : _variable;
      case _Shape.other:
        return _variable;
    }
  }

  /// `list[int]`, but not `Optional[int]`: that can also be None.
  bool _isTypeSubscript(_Node node, _Scope scope) {
    final entity = _evaluate(node.base!, scope);
    return entity.isType &&
        (entity.builtin != null ||
            entity.library != null &&
                !const {'Optional', 'Union', 'Callable'}
                    .contains(entity.library!.$2));
  }

  _Entity _evaluate(_Node node, _Scope scope) {
    if (node.shape != _Shape.name || _depth > _maxBrackets) return _unknown;
    final base = node.base;
    if (base == null) {
      return _resolve(scope, _values[node.token], tokens.start[node.token])
          .value;
    }
    _depth++;
    final entity = _evaluate(base, scope);
    _depth--;
    return _attribute(entity, _values[node.token], false).value;
  }

  _Entity _attribute(_Entity base, int name, bool called) {
    final text = tokens.names[name];
    if (base.kind == PythonNameKind.module) {
      final module = base.module;
      final path = '$module.$text';
      final isModule =
          _importedPaths.contains(path) || _moduleNames(path) != null;
      final kind = _moduleNames(module)?[text];
      if (kind != null && !(isModule && kind == PythonNameKind.variable)) {
        final entity = _fromLibrary(module!, text, kind);
        return kind == PythonNameKind.alias
            ? _Entity(PythonNameKind.variable, held: entity)
            : entity;
      }
      if (isModule) return _Entity(PythonNameKind.module, module: path);
      final entity = _byConvention(text, called);
      return identical(entity, _unknown) ? _variable : entity;
    }
    final cls = base.cls;
    if (cls != null) {
      final entity = _member(cls, name, {});
      if (entity != null) return entity;
    }
    if (identical(base, _imported)) {
      // Perhaps a module: `models.Model`.
      final entity = _byConvention(text, called);
      if (entity.isType) return entity;
    }
    if (called ||
        base.isType &&
            (_builtinMethods[base.builtin]?.contains(text) ?? false)) {
      return _function;
    }
    return _isCapitals(text) ? _constant : _variable;
  }

  _Entity? _member(_Class cls, int name, Set<_Class> seen) {
    if (seen.length > _maxBrackets || !seen.add(cls)) return null;
    final bindings = cls.scope.bindings[name];
    if (bindings != null) {
      final binding = bindings.telling.last;
      if (binding.kind == _BindingKind.value &&
          !tokens.names[name].startsWith('__') &&
          _isEnum(cls)) {
        return _constant;
      }
      return _entity(binding, name);
    }
    final attributes = cls.attributes[name];
    if (attributes != null) {
      return _entity(
          cls.telling[name] ??= attributes.lastWhere((b) => !b.isNone,
              orElse: () => attributes.last),
          name);
    }
    for (final (i, end) in cls.bases) {
      final node = _parse(i, end);
      if (node == null) continue;
      final entity = _evaluate(node, cls.outer);
      if (entity.isType && entity.cls != null) {
        final found = _member(entity.cls!, name, seen);
        if (found != null) return found;
      }
    }
    return null;
  }

  bool _isEnum(_Class cls) {
    final known = cls.isEnum;
    if (known != null) return known;
    cls.isEnum = false; // Until proven otherwise, also for loops.
    if (_depth > _maxBrackets) return false;
    _depth++;
    final isEnum = _hasEnumBase(cls);
    _depth--;
    return cls.isEnum = isEnum;
  }

  bool _hasEnumBase(_Class cls) {
    for (final (i, end) in cls.bases) {
      final node = _parse(i, end);
      if (node == null) continue;
      final entity = _evaluate(node, cls.outer);
      final library = entity.library;
      if (library != null &&
              library.$1 == 'enum' &&
              _enums.contains(library.$2) ||
          entity.isType && entity.cls != null && _isEnum(entity.cls!)) {
        return true;
      }
    }
    return false;
  }
}

/// `MAX_SIZE`: at least one letter, and only capitals.
bool _isCapitals(String name) {
  var letter = false;
  for (var i = 0; i < name.length; i++) {
    final c = name.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5a) {
      letter = true;
    } else if (c != 0x5f && !_isDigit(c)) {
      return false;
    }
  }
  return letter;
}

/// What a name from a library that isn't known most likely is.
_Entity _byConvention(String name, bool called) {
  var i = 0;
  while (i < name.length && name.codeUnitAt(i) == 0x5f) {
    i++;
  }
  if (i == name.length) return _unknown;
  final first = name[i];
  if (first.toLowerCase() == first) return called ? _function : _unknown;
  return called || name.toUpperCase() != name ? _type : _constant;
}
