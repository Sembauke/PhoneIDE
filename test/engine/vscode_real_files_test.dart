/// Highlights real files in every language both here and with the engine,
/// grammars and theme of the VS Code that is installed on this computer, and
/// compares the color and the grammar's scopes of every character.
///
/// The files are whatever this computer has (documentation, Node.js packages,
/// VS Code itself), because they are too many, and not ours, to keep here. Set
/// HIGHLIGHT_FILES to folders, separated by `:`, to use those instead, and
/// HIGHLIGHT_LIMIT to change how many files to take for each language.
///
/// Skipped without VS Code (VSCODE_APP can name its `resources/app` folder) or
/// Node.js. Python has more tests of its own in python_real_files_test.dart:
/// there, PhoneIDE knows more than VS Code does without extensions, so this
/// one compares what the grammar says.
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
import 'package:phone_ide/highlighting/engine/scope_theme.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';
import 'package:phone_ide/phone_ide.dart';

final _environment = Platform.environment;
final int _limit = int.parse(_environment['HIGHLIGHT_LIMIT'] ?? '600');
const _parts = 6;

/// VS Code's Dark Modern theme.
const _theme = EditorSyntaxTheme(
  foreground: Color(0xffcccccc),
  punctuation: Color(0xffcccccc),
  operator: Color(0xffcccccc),
  comment: Color(0xff6a9955),
  string: Color(0xffce9178),
  keyword: Color(0xff569cd6),
  controlKeyword: Color(0xffc586c0),
  number: Color(0xffb5cea8),
  function: Color(0xffdcdcaa),
  tag: Color(0xff569cd6),
  tagPunctuation: Color(0xff808080),
  attribute: Color(0xff9cdcfe),
  variable: Color(0xff9cdcfe),
  property: Color(0xff9cdcfe),
  constant: Color(0xff4fc1ff),
  type: Color(0xff4ec9b0),
  selector: Color(0xffd7ba7d),
  escape: Color(0xffd7ba7d),
  regexp: Color(0xffd16969),
  invalid: Color(0xfff44747),
);

/// Grays that VS Code uses for plain text, which PhoneIDE has one color for.
const _plain = {'#D4D4D4', '#C8C8C8'};

const _languages = {
  'css': {'.css'},
  'html': {'.html', '.htm'},
  'javascript': {'.js', '.mjs', '.cjs'},
  'jsx': {'.jsx'},
  'typescript': {'.ts'},
  'tsx': {'.tsx'},
  'python': {'.py'},
};

/// PhoneIDE has one grammar for JSX and TSX; only the names' ends differ.
final _suffix = RegExp(r'(?:\.tsx|(?:\.js)?\.jsx)(?= |$)');
final _tag = RegExp(r'</[A-Za-z][\w.]*>|/>');

class _Grammars implements GrammarRepository {
  _Grammars(Map<String, String> sources) {
    for (final source in sources.values) {
      final grammar =
          Grammar.fromJson(jsonDecode(source) as Map<String, Object?>);
      final compiled = CompiledGrammar.compile(grammar, this);
      _byScopeName[compiled.scopeName] = compiled;
    }
  }

  final _byScopeName = <String, CompiledGrammar>{};

  @override
  CompiledGrammar? byScopeName(String scopeName) => _byScopeName[scopeName];
}

const _scopeNames = {
  'css': 'source.css',
  'html': 'text.html.derivative',
  'javascript': 'source.js',
  'jsx': 'source.tsx',
  'typescript': 'source.ts',
  'tsx': 'source.tsx',
  'python': 'source.python',
};

class _Result {
  final characters = <String, int>{};
  final differences = <String, List<String>>{};
}

/// Compares the files listed in [list] with what VS Code made of them.
_Result _compare(Map<String, String> sources, List<String> list, String output) {
  final grammars = _Grammars(sources);
  final theirs = File(output).readAsLinesSync();
  final styles = [
    for (final style in File('$output.styles').readAsLinesSync())
      _normalize(style),
  ];
  final ours = <String, String>{};
  final result = _Result();
  var at = 0;
  for (final entry in list) {
    final [language, path] = entry.split('\t');
    if (theirs[at++] != 'F$path') throw StateError('out of step at $path');
    final grammar = grammars.byScopeName(_scopeNames[language]!)!;
    final text = File(path).readAsStringSync();
    result.characters.update(language, (n) => n + text.length,
        ifAbsent: () => text.length);
    final differences = result.differences[language] ??= [];
    var state = TokenizerState.empty;
    var row = 0;
    for (final line in text.split('\n')) {
      row++;
      final tokenized = tokenizeLine(grammar, line, state);
      state = tokenized.endState;

      final mine = <(int, String)>[];
      void add(int start, List<String> scopes, String part) {
        final names = scopes.join(' ');
        final style = ours[names] ??= _normalize(
            '#${colorForScopes(scopes, _theme).toARGB32().toRadixString(16).substring(2)} $names');
        if (mine.isEmpty || mine.last.$2 != style) mine.add((start, style));
      }

      var end = 0;
      for (final token in tokenized.tokens) {
        if (token.start > end) add(end, const [], '');
        add(token.start, token.scopes, '');
        end = token.end;
      }
      if (end < line.length) add(end, const [], '');

      final expected = <(int, String)>[];
      for (final part in theirs[at++].split(' ')) {
        if (part.isEmpty) continue;
        final colon = part.indexOf(':');
        final style = styles[int.parse(part.substring(colon + 1))];
        if (expected.isNotEmpty && expected.last.$2 == style) continue;
        expected.add((int.parse(part.substring(0, colon)), style));
      }

      for (var i = 0; i < max(mine.length, expected.length); i++) {
        final a = i < mine.length ? mine[i] : null;
        final b = i < expected.length ? expected[i] : null;
        if (a == b) continue;
        final column = min(a?.$1 ?? line.length, b?.$1 ?? line.length);
        differences.add('$path:$row:${column + 1}\n'
            '    ${line.substring(max(0, column - 40), min(line.length, column + 60))}\n'
            '    VS Code:  $b\n    PhoneIDE: $a');
        break;
      }
    }
  }
  return result;
}

String _normalize(String style) {
  final color = style.substring(0, 7).toUpperCase();
  final scopes = style.substring(7).replaceAll(_suffix, '').trim();
  return '${_plain.contains(color) ? '#CCCCCC' : color} $scopes';
}

/// The first [_limit] files for each language, in an order that is random but
/// always the same.
Map<String, List<String>> _collect(List<String> folders) {
  final found = {for (final language in _languages.keys) language: <String>[]};
  final byExtension = {
    for (final MapEntry(:key, :value) in _languages.entries)
      for (final extension in value) extension: key,
  };
  final pending = [for (final folder in folders) Directory(folder)];
  while (pending.isNotEmpty) {
    final List<FileSystemEntity> entries;
    try {
      entries = pending.removeLast().listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    for (final entry in entries) {
      if (entry is Directory) {
        pending.add(entry);
      } else if (entry is File) {
        final dot = entry.path.lastIndexOf('.');
        final language = dot < 0 ? null : byExtension[entry.path.substring(dot)];
        if (language != null) found[language]!.add(entry.path);
      }
    }
  }

  final seen = <int>{};
  // Null for what isn't text that a person wrote: minified, or not UTF-8.
  String? read(String path) {
    try {
      final file = File(path);
      if (file.lengthSync() > 150000) return null;
      final text = file.readAsStringSync();
      if (text.contains('\r') || text.contains('\u{feff}')) return null;
      if (text.split('\n').any((line) => line.length > 1000)) return null;
      return text.trim().isEmpty || !seen.add(text.hashCode) ? null : text;
    } on FileSystemException {
      return null;
    }
  }

  final result = <String, List<String>>{};
  // Most JSX is in files that end in .js.
  final withTags = <String>[];
  for (final language in _languages.keys) {
    final paths = found[language]!
      ..sort()
      ..shuffle(Random(1));
    final chosen = result[language] = [];
    for (final path in paths) {
      if (chosen.length >= _limit &&
          (language != 'javascript' || withTags.length >= _limit)) {
        break;
      }
      final text = read(path);
      if (text == null) continue;
      if (chosen.length < _limit) chosen.add(path);
      if (language == 'javascript' && _tag.hasMatch(text)) withTags.add(path);
    }
  }
  final jsx = result['jsx']!;
  jsx.addAll(withTags.take(_limit - jsx.length));
  return result;
}

String? _findVsCode() {
  final home = _environment['HOME'] ?? '';
  for (final folder in [
    _environment['VSCODE_APP'],
    '/usr/share/code/resources/app',
    '/usr/lib/code/resources/app',
    '/snap/code/current/usr/share/code/resources/app',
    '/Applications/Visual Studio Code.app/Contents/Resources/app',
    '$home/Applications/Visual Studio Code.app/Contents/Resources/app',
  ]) {
    if (folder != null && Directory('$folder/extensions').existsSync()) {
      return folder;
    }
  }
  return null;
}

void main() {
  test('real files look the same as in VS Code', () async {
    final app = _findVsCode();
    final node = await Process.run('node', ['--version'])
        .then((result) => result.exitCode == 0, onError: (_) => false);
    if (app == null || !node) {
      markTestSkipped('needs VS Code and Node.js');
      return;
    }

    final chosen = await Isolate.run(() {
      final folders = _environment['HIGHLIGHT_FILES']?.split(':');
      final nodeFolder =
          File(Process.runSync('node', ['-p', 'process.execPath']).stdout
                  .toString()
                  .trim())
              .parent
              .parent
              .path;
      return _collect(folders ??
          [app, '/usr/share', '/usr/lib', '$nodeFolder/lib', '/snap', '/opt']);
    });
    chosen['python']!.add('test/fixtures/python_syntax.py');
    final all = [
      for (final MapEntry(:key, :value) in chosen.entries)
        for (final path in value) '$key\t$path',
    ]..shuffle(Random(1));
    final lists = [
      for (var i = 0; i < _parts; i++)
        [for (var j = i; j < all.length; j += _parts) all[j]],
    ];

    final work = Directory.systemTemp.createTempSync('vscode_compare');
    addTearDown(() => work.deleteSync(recursive: true));
    final sources = {
      for (final file in Directory('assets/grammars').listSync())
        if (file.path.endsWith('.json'))
          file.path: File(file.path).readAsStringSync(),
    };
    final results = await Future.wait([
      for (final (i, list) in lists.indexed)
        _runPart(app, '${work.path}/$i', sources, list),
    ]);

    final problems = <String>[];
    for (final language in _languages.keys) {
      var characters = 0;
      final differences = <String>[];
      for (final result in results) {
        characters += result.characters[language] ?? 0;
        differences.addAll(result.differences[language] ?? const []);
      }
      // ignore: avoid_print
      print('$language: ${chosen[language]!.length} files, '
          '$characters characters, ${differences.length} lines differ');
      if (differences.isNotEmpty) {
        differences.sort();
        problems.add('$language: ${differences.length} lines differ\n'
            '${differences.take(12).join('\n')}');
      }
    }
    expect(problems.length, 0, reason: problems.join('\n\n'));
  });
}

Future<_Result> _runPart(String app, String folder,
    Map<String, String> sources, List<String> list) async {
  Directory(folder).createSync();
  File('$folder/list').writeAsStringSync(list.join('\n'));
  final result = await Process.run('node', [
    'tool/vscode_compare/tokenize.js', app, folder, '$folder/list', //
    '$folder/tokens',
  ]);
  if (result.exitCode != 0) throw StateError('${result.stderr}');
  return Isolate.run(() => _compare(sources, list, '$folder/tokens'));
}
