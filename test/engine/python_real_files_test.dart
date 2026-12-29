/// Highlights thousands of real Python files and checks every name, comment,
/// string, number, keyword, operator and bracket in them against Python itself.
///
/// The files are the ones that come with the Python on this computer, because
/// they are too many, and not ours, to keep here. `reference.py` reads them
/// with Python's own tokenizer and parser and says what everything is; the
/// colors that the highlighter gives them have to agree.
///
/// Without Python 3.12 or newer these tests are skipped. To check other files
/// as well, list files or folders in PYTHON_FILES, separated by `:`.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/compiled_grammar.dart';
import 'package:phone_ide/highlighting/engine/grammar.dart';
import 'package:phone_ide/highlighting/engine/incremental_highlighter.dart';
import 'package:phone_ide/phone_ide.dart';

const _reference = 'tool/python_names/reference.py';

/// Rare syntax that real files may not have.
const _ownFile = 'test/fixtures/python_syntax.py';

const _isolates = 6;

/// A theme in which every color says what it is for.
const _fields = [
  'foreground', 'comment', 'string', 'keyword', 'number', 'function', 'tag', //
  'attribute', 'variable', 'type', 'operator', 'punctuation', 'invalid',
  'property', 'selector', 'controlKeyword', 'constant', 'regexp', 'escape',
  'tagPunctuation',
];
Color _color(String field) => Color(0xff000000 + _fields.indexOf(field));
final _theme = EditorSyntaxTheme(
  foreground: _color('foreground'),
  comment: _color('comment'),
  string: _color('string'),
  keyword: _color('keyword'),
  number: _color('number'),
  function: _color('function'),
  tag: _color('tag'),
  attribute: _color('attribute'),
  variable: _color('variable'),
  type: _color('type'),
  operator: _color('operator'),
  punctuation: _color('punctuation'),
  invalid: _color('invalid'),
  property: _color('property'),
  selector: _color('selector'),
  controlKeyword: _color('controlKeyword'),
  constant: _color('constant'),
  regexp: _color('regexp'),
  escape: _color('escape'),
  tagPunctuation: _color('tagPunctuation'),
);

class _Repository implements GrammarRepository {
  late final CompiledGrammar grammar;
  @override
  CompiledGrammar? byScopeName(String scopeName) =>
      scopeName == grammar.scopeName ? grammar : null;
}

/// The field that each character of [text] gets its color from.
List<String> _paint(IncrementalHighlighter highlighter, String text) {
  final painted = <String>[];
  final written = StringBuffer();
  void visit(TextSpan span, Color? inherited) {
    final color = span.style?.color ?? inherited;
    final part = span.text;
    if (part != null) {
      written.write(part);
      final field = _fields[color!.toARGB32() & 0xff];
      for (var i = 0; i < part.length; i++) {
        painted.add(field);
      }
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child as TextSpan, color);
    }
  }

  visit(highlighter.buildTextSpan(text, syntaxTheme: _theme), null);
  if (written.toString() != text) throw StateError('the text itself changed');
  return painted;
}

final _codeTag = RegExp(r'\b(?:NOTE|XXX|HACK|FIXME|BUG|TODO)\b');
final _quote = RegExp('["\']');

/// Valid code that the grammar marks as an error: a `;` that ends a line, two
/// signs in a row, the `->` of a generic function, and a decorator that goes on
/// after a call. VS Code uses the same grammar and shows them the same way,
/// also with its Python extension, so PhoneIDE does too.
bool _isMarkedInVsCode(String text, int offset) {
  final start = text.lastIndexOf('\n', offset) + 1;
  final before = text.substring(start, offset);
  final after = text.substring(offset, min(offset + 2, text.length));
  return switch (text[offset]) {
    ';' => _lineEnd.matchAsPrefix(text, offset + 1) != null,
    '-' when after == '->' => true,
    '+' || '-' => before.endsWith(text[offset]) || after == text[offset] * 2,
    _ => _decoratorCall.hasMatch(before),
  };
}

final _lineEnd = RegExp(r'[ \t]*(?:#.*)?(?:\n|$)');
final _decoratorCall = RegExp(r'^\s*@[\w.]+\(.*\)');

/// Compares one file with its line from the reference. Returns the number of
/// things checked, and what is wrong with them.
(int, List<String>) _checkFile(IncrementalHighlighter highlighter, String line) {
  final [path, names, others] = line.split('\t');
  final text = File(path).readAsStringSync();
  final painted = _paint(highlighter, text);
  final problems = <String>[];
  var checked = 0;

  void check(int offset, int end, String what, Set<String> allowed) {
    checked++;
    final found = painted[offset];
    if (allowed.contains(found)) return;
    if (found == 'invalid' && _isMarkedInVsCode(text, offset)) return;
    final row = '\n'.allMatches(text.substring(0, offset)).length;
    problems.add('$path:${row + 1}: $what `${text.substring(offset, end)}` '
        'is colored as $found in: ${text.split('\n')[row].trim()}');
  }

  for (final entry in names.split(' ')) {
    if (entry.isEmpty) continue;
    final offset = int.parse(entry.substring(0, entry.length - 1));
    final self = text.startsWith(RegExp(r'(?:self|cls)\b'), offset);
    final end = min(offset + 20, text.length);
    switch (entry[entry.length - 1]) {
      case 'f':
        check(offset, end, 'function', const {'function'});
      case 't':
        check(offset, end, 'type', {'type', if (self) 'keyword'});
      case 'm':
        check(offset, end, 'module', const {'type'});
      case 'v' || 'k':
        check(offset, end, 'variable', {'variable', if (self) 'keyword'});
      case 'c':
        check(offset, end, 'constant', const {'constant'});
      default:
        // The grammar's to color: `__name__`, a base class, a decorator.
        check(offset, end, 'unknown name', const {
          'foreground', 'variable', 'function', 'type', 'keyword', //
        });
    }
  }

  for (final entry in others.split(' ')) {
    // VS Code's grammar can't read some of the rare syntax in our own file.
    // vscode_real_files_test.dart checks that we do the same with it.
    if (entry.isEmpty || path.endsWith(_ownFile)) continue;
    final [start, stop] = entry
        .substring(0, entry.length - 1)
        .split(':')
        .map(int.parse)
        .toList();
    switch (entry[entry.length - 1]) {
      case '#':
        final tags = {
          for (final tag in _codeTag.allMatches(text.substring(start, stop)))
            for (var i = tag.start; i < tag.end; i++) start + i,
        };
        for (var i = start; i < stop; i++) {
          check(i, stop, 'comment', {'comment', if (tags.contains(i)) 'keyword'});
        }
      case 'n':
        // `0x` and `j` are colored like keywords, as in VS Code.
        check(start, stop, 'number', const {'number', 'keyword'});
      case 'w':
        check(start, stop, 'keyword', const {'keyword', 'controlKeyword'});
      case 'o':
        // The @ of a decorator is part of it, and -> and {} have a color too.
        check(start, stop, 'operator', const {
          'foreground', 'operator', 'punctuation', 'keyword', 'function', //
          'variable',
        });
      case 's':
        // Inside, a string can have any color (`\n`, `{}`, a regular
        // expression), so look at its quotes.
        final token = text.substring(start, stop);
        final open = token.indexOf(_quote);
        // Part of an f-string can start or end with a quote that is escaped.
        Set<String> colors(int offset) => {
              'string',
              'regexp',
              if (offset > 0 && text[offset - 1] == r'\') ...{
                'escape', 'foreground', //
              },
            };
        if (open >= 0 && open <= 2) {
          check(start + open, stop, 'string', colors(start + open));
        }
        if (open >= 0 && token.endsWith(token[open])) {
          check(stop - 1, stop, 'end of string', colors(stop - 1));
        }
    }
  }
  return (checked, problems);
}

(int, List<String>) _checkFiles((String, List<String>) work) {
  final (grammar, lines) = work;
  final repository = _Repository();
  repository.grammar = CompiledGrammar.compile(
      Grammar.fromJson(jsonDecode(grammar) as Map<String, Object?>),
      repository);
  var checked = 0;
  final problems = <String>[];
  for (final line in lines) {
    final result = _checkFile(IncrementalHighlighter(repository.grammar), line);
    checked += result.$1;
    problems.addAll(result.$2);
  }
  return (checked, problems);
}

/// The Python on this computer, and the folders with its files.
Future<(String, List<String>)?> _findPython() async {
  for (final python in ['python3', 'python']) {
    try {
      final result = await Process.run(python, [
        '-c',
        'import sys, sysconfig\n'
            'assert sys.version_info >= (3, 12)\n'
            'print(sysconfig.get_path("stdlib"))\n'
            'print(*filter(None, sys.path[1:]), sep="\\n")',
      ]);
      if (result.exitCode != 0) continue;
      final found = LineSplitter.split(result.stdout as String)
          .where((path) => Directory(path).existsSync())
          .toSet();
      // Leave out folders that are inside another one.
      return (
        python,
        [
          for (final path in found)
            if (!found.any((other) => path.startsWith('$other/'))) path,
        ],
      );
    } on ProcessException {
      continue;
    }
  }
  return null;
}

void main() {
  test('every token in thousands of real files has the right color', () async {
    final python = await _findPython();
    if (python == null) {
      markTestSkipped('needs Python 3.12 or newer');
      return;
    }
    final (command, folders) = python;
    final more = Platform.environment['PYTHON_FILES'] ?? '';
    final temporary = Directory.systemTemp.createTempSync('python_names');
    addTearDown(() => temporary.deleteSync(recursive: true));
    final output = '${temporary.path}/reference.txt';
    final result = await Process.run(command, [
      '-B', '-W', 'ignore', _reference, output, _ownFile, //
      ...folders,
      ...more.split(':').where((path) => path.isNotEmpty),
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');

    final all = File(output).readAsLinesSync();
    final lines = all.where((line) => !line.contains('\t!')).toList();
    expect(lines.first, startsWith(_ownFile));
    // Shuffled, so that every isolate gets its share of the long files.
    lines.shuffle(Random(1));
    final grammar = File('assets/grammars/python.json').readAsStringSync();
    final results = await Future.wait([
      for (var i = 0; i < _isolates; i++)
        Isolate.run(_job(grammar, [
          for (var j = i; j < lines.length; j += _isolates) lines[j],
        ])),
    ]);

    final checked = results.fold(0, (sum, result) => sum + result.$1);
    final problems = [for (final result in results) ...result.$2]..sort();
    // ignore: avoid_print
    print('Checked $checked tokens in ${lines.length} files '
        '(${all.length - lines.length} are not valid Python for this version).');
    expect(problems.length, 0, reason: problems.take(40).join('\n'));
  });
}

/// Made here, so that the isolate gets nothing but the work.
(int, List<String>) Function() _job(String grammar, List<String> lines) =>
    () => _checkFiles((grammar, lines));
