import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/free_spacing.dart';
import 'package:phone_ide/highlighting/engine/required_characters.dart';

void main() {
  /// Checks that [pattern] needs exactly the characters in [expected].
  void check(String pattern, String expected, {bool caseSensitive = true}) {
    final required =
        requiredCharacters(RegExp(pattern, caseSensitive: caseSensitive));
    for (var char = 32; char < 127; char++) {
      final text = String.fromCharCode(char);
      expect(CharacterSet.of(text).containsAll(required) || expected.isEmpty,
          expected.isEmpty || expected == text,
          reason: '$pattern with only $text');
      expect(
          CharacterSet.of(expected.replaceAll(text, '')).containsAll(required),
          !expected.contains(text),
          reason: '$pattern without $text');
    }
  }

  test('literals are required, also in groups and where it looks around', () {
    check('ab', 'ab');
    check(r'\(\\\.', r'(\.');
    check('(a)(?:b)(?<name>c)', 'abc');
    check('(?<=a)b(?=c)', 'abc');
    check('a+b{2}c{1,}', 'abc');
    check('a+?b', 'ab');
    check('{a}', '{a}');
  });

  test('what can be left out is not required', () {
    check('a*b?c{0,2}d', 'd');
    check('a*?b??c', 'c');
    check('(ab)?(?=c)*d', 'd');
    check('(?!a)(?<!b)c', 'c');
    check('a|b', '');
    check('ab|bc', 'b');
    check('(ab|b(c|d))e', 'be');
    check('(a|)', '');
  });

  test('classes and escapes are not literals', () {
    check(r'[<>]a[^\]b]c', 'ac');
    check(r'\bword\s\d\w', 'word');
    check(r'\x41\u0042(c)\1', 'c');
    check('^.\$a', 'a');
    check('aB<', '<', caseSensitive: false);
  });

  test('no pattern of a grammar matches without what it requires', () {
    // Every line of the grammars themselves and of this package's code.
    final lines = [
      for (final folder in ['lib', 'test'])
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File && file.path.endsWith('.dart'))
            ...file.readAsLinesSync(),
      '<a href="#">x</a>', '.a:hover { color: #fff; }', 'def f(a: int): pass',
    ];
    final sample = [
      for (var i = lines.length - 1; i >= 0; i -= lines.length ~/ 400) lines[i],
    ];
    final patterns = <String>{};
    void collect(Object? value) {
      if (value is List) value.forEach(collect);
      if (value is! Map) return;
      for (final MapEntry(:key, :value) in value.entries) {
        if (value is String && const {'match', 'begin', 'end'}.contains(key)) {
          patterns.add(value);
        } else {
          collect(value);
        }
      }
    }

    for (final file in Directory('assets/grammars').listSync()) {
      if (!file.path.endsWith('.json')) continue;
      collect(jsonDecode((file as File).readAsStringSync()));
    }
    var checked = 0;
    for (final pattern in patterns) {
      final normalized = normalizePattern(pattern);
      final RegExp regex;
      try {
        regex = RegExp(normalized.source,
            caseSensitive: normalized.caseSensitive,
            unicode: normalized.unicode);
      } on FormatException {
        continue;
      }
      final required = requiredCharacters(regex);
      for (final line in sample) {
        if (CharacterSet.of(line).containsAll(required)) continue;
        checked++;
        expect(regex.hasMatch(line), isFalse, reason: '$pattern on $line');
      }
    }
    expect(checked, greaterThan(10000));
  });
}
