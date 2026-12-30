import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/highlighting/engine/names/python_names.dart';
import 'package:phone_ide/highlighting/engine/names/name_kind.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';
import 'package:phone_ide/phone_ide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../editor_test_helpers.dart';

const function = NameKind.function;
const type = NameKind.type;
const module = NameKind.module;
const variable = NameKind.variable;
const constant = NameKind.constant;
const unknown = NameKind.unknown;

/// Checks the kind of the names between `«` and `»` in [marked], in order.
void check(String marked, List<NameKind> expected) {
  final starts = <int>[];
  final code = StringBuffer();
  for (final part in marked.split(RegExp(r'(?=«)|»'))) {
    if (part.startsWith('«')) starts.add(code.length);
    code.write(part.replaceFirst('«', ''));
  }
  final names = pythonNames('$code');
  final kinds = {
    for (var i = 0; i < names.length; i++) names.starts[i]: names.kinds[i],
  };
  expect([for (final start in starts) kinds[start]], expected,
      reason: '$code');
}

void main() {
  group('names a file defines', () {
    test('functions, wherever they are used', () {
      check('def greet(name): pass\n«greet»("Ann")\nsay = «greet»\n«say»()',
          [function, function, variable]);
      check('def main(): «later»()\ndef later(): pass', [function]);
    });

    test('a name that is defined nowhere stays plain', () {
      check('«gret»("Ann")', [unknown]);
    });

    test('classes and what is made from them', () {
      check('class Dog: pass\nrex = «Dog»()\n«rex»', [type, variable]);
      check('from collections import namedtuple\n'
          'Point = namedtuple("Point", "x y")\n«Point»(1, 2)', [type]);
      check('from builtins import int as integer, print as show, IOError as E\n'
          '«integer»(3)\n«show»(«E»)', [type, function, type]);
      check('import builtins\nbuiltins.«int»(builtins.«len»("a"))',
          [type, function]);
      check('Number = int | None\nNames = list[str]\n«Number», «Names»',
          [variable, type]);
    });

    test('another name for a class is a type if that is all it is for', () {
      const dog = 'class Dog: pass\n';
      check('${dog}Pet = Dog\n«Pet»()', [type]);
      check('${dog}class A:\n  kind = Dog\n  def f(self): self.«kind»()',
          [variable]);
      check('${dog}class A:\n  def f(self):\n    self.kind = Dog\n'
          '    self.«kind»()', [variable]);
      check('${dog}def f(kind=None):\n  kind = Dog\n  «kind»()', [variable]);
      check('«kind» = type(3)', [type]);
      // What it is another name for still tells what its members are.
      check('class Dog:\n  def bark(self): pass\nclass A:\n  kind = Dog\n'
          'A.kind.«bark»', [function]);
    });

    test('type variables are variables', () {
      check('from typing import TypeVar\nT = TypeVar("T")\n'
          'Item = TypeVar("Item")\n«T», «Item»', [constant, variable]);
    });

    test('Final makes a constant', () {
      check('from typing import Final\nlimit: Final = 3\n'
          'size: Final[int] = 3\n«limit», «size»', [constant, constant]);
    });

    test('variables, parameters and constants', () {
      check('total = 0\nMAX = 3\n«total», «MAX»', [variable, constant]);
      check('def f(callback): return «callback»()', [variable]);
      check('for item in items: «item»', [variable]);
      check('with open("f") as file: «file»', [variable]);
      check('if (size := 3) > 2: «size»', [variable]);
      check('match point:\n  case [x, *rest]: «x», «rest»',
          [variable, variable]);
      check('match point:\n  case «_»: pass', [variable]);
      check('square = lambda n: «n» * 2\n«square»(3)', [variable, variable]);
    });

    test('follow scopes', () {
      check('def size(): pass\ndef f(size): return «size»\n«size»()',
          [variable, function]);
      check('def x(): pass\n[«x» for x in y]\n«x»', [variable, function]);
      check('class A:\n  def run(self): pass\n  def go(self): return «run»',
          [unknown]);
      check('def f():\n  global g\n  g = 1\n«g»', [variable]);
    });

    test('what is defined or imported stays that', () {
      check('def area(): pass\n«area»\n«area» = 3\n«area»',
          [function, function, function]);
      check('try: import json\nexcept ImportError: json = None\n«json»',
          [module]);
      check('def f(): pass\nf = wrap(f)\n«f»()', [function]);
      check('list = [1]\n«list»\n«str»(1)', [variable, type]);
    });
  });

  group('members', () {
    test('of a class, through self, the class and an instance', () {
      check(
          'class Dog:\n'
          '  legs = 4\n'
          '  def __init__(self): self.name = "Rex"\n'
          '  def bark(self): return self.«name», self.«legs», self.«bark»\n'
          '  @property\n'
          '  def age(self): return 3\n'
          'rex = Dog()\n'
          'rex.«bark», rex.«age», Dog.«bark»',
          [variable, variable, function, function, variable, function]);
    });

    test('a property is a variable where it is defined too', () {
      check('class Dog:\n  @property\n  def «age»(self): return 3\n'
          '  @«age».setter\n  def «age»(self, value): pass',
          [variable, variable, variable]);
    });

    test('of a base class', () {
      check('class A:\n  def a(self): pass\nclass B(A): pass\nB().a\n'
          'b = B()\nb.«a»', [function]);
    });

    test('of an enum, also where they are defined', () {
      check('from enum import Enum\nclass C(Enum):\n  «red» = 1\nC.«red»',
          [constant, constant]);
      check('from enum import Enum\nclass Color(Enum):\n  red = 1\n'
          'Color.«red»', [constant]);
    });

    test('of something unknown go by how they are used', () {
      check('x.«run»(); x.«name»; x.«MAX»', [function, variable, constant]);
      check('name.«upper»(); str.«upper»', [function, function]);
    });
  });

  group('imports', () {
    test('from the standard library are known', () {
      check('import random\n«random».«randint»(1, 6); «random».«Random»',
          [module, variable, module, type]);
      check('from math import pi, sqrt as root\n«pi», «root»',
          [constant, function]);
      check('import threading\nfrom threading import Lock\n'
          'threading.«Lock»(), «Lock»()', [variable, type]);
      check('from os import path\n«path».«join»("a")', [variable, function]);
      check('import datetime as dt\ndt.«datetime».«now»()', [type, function]);
      check('from turtle import *\n«forward»(10); «Turtle»; «nope»()',
          [function, type, unknown]);
      check('import os\nos.«path».«join»("a")', [module, function]);
    });

    test('from elsewhere go by how they are written and used', () {
      check('from django.db import models\n'
          'class A(models.«Model»): x = models.«CharField»()\n'
          'models.«go»(models.«CASCADE»)', [type, type, function, constant]);
      check('import numpy as np\n«np».«zeros»(3); np.«ndarray»; np.«DataFrame»',
          [module, function, variable, type]);
      check('from flask import Flask, request, jsonify\n'
          '«Flask»; «request»; «jsonify»({})', [type, unknown, function]);
    });
  });

  group('while typing', () {
    const rest = '\ndef greet(): pass\n«greet»()';
    for (final broken in [
      'print("hi"',
      'print("hi',
      'x = [1, 2',
      'f"{x',
      'def foo(a, b',
      'def foo(a)',
      'class A(',
      'if x',
      'x = ',
      'x.',
      'from math import',
      'import',
      '@',
      'lambda',
      'x = (1]',
      ')',
      'for',
      'match x:',
    ]) {
      test('`$broken` leaves the rest alone', () {
        check('$broken$rest', [function]);
      });
    }

    test('a block header without its closing bracket still has a block', () {
      check('def add(«a», «b»\n    «total» = a + b\n    print(«total»)',
          [variable, variable, variable, variable]);
      check('for i in range(3\n    if i > 1:\n        n = i\n«n»', [variable]);
      check('class Dog(Animal\n    «MAX» = 3', [constant]);
      // Not where the header itself goes on.
      check('if any(x\n    for «x» in y', [variable]);
    });

    test(r'a half-typed \N{ ends with its string', () {
      check('x = f"\\N{BUL"\n«y» = len(«x»)\nprint({«y»})',
          [variable, variable, variable]);
    });

    test('neither endless nesting nor repetition is a problem', () {
      final watch = Stopwatch()..start();
      for (final code in [
        'class A: ' * 20000,
        'if x: ' * 20000,
        'f"${'{a:' * 20000}',
        'x${'.a' * 20000}',
        [for (var i = 0; i < 9000; i++) 'class C$i(C${i - 1}): pass\nC$i.m']
            .join('\n'),
        'class A:\n  def f(self):\n${'    self.a = None\n' * 9000}',
      ]) {
        pythonNames(code);
      }
      expect(watch.elapsedMilliseconds, lessThan(5000));
    });

    test('nothing fails, whatever is cut off', () {
      const code = '@deco(1)\nasync def f[T: int](a, *b: T, c=1, **d) -> x:\n'
          '  """doc"""\n  async with a as (b, c): yield\n'
          '  match a:\n    case {"k": [x, *_], **r} | A(b=c) as d if d: pass\n'
          'class A(B, metaclass=C):\n\tx: int = lambda a, b=1: [i for i in a]\n'
          'try: from .a import (b as c,)\nexcept* (E, F) as g: del a[1:2]\n'
          'type X[T] = f"{a!r:>{b}} {c=} {{}}" + rb"\\x" + 1.5e-3j\n'
          'nonlocal a; global b; a, *b = c.d = e if f else (yield g)\n';
      for (var i = 0; i <= code.length; i++) {
        pythonNames(code.substring(0, i));
        pythonNames(code.substring(i));
        for (final c in ['(', ')', '"', "'", '"""', '{', 'f"{', '\n', ':']) {
          pythonNames(code.substring(0, i) + c + code.substring(i));
        }
      }
      pythonNames('(' * 100000);
      pythonNames('f"{' * 10000);
      pythonNames('lambda: ' * 10000);
      pythonNames('x = ${'a.b(' * 5000}');
      pythonNames([for (var i = 0; i < 5000; i++) 'a${i + 1} = a$i'].join('\n'));
      pythonNames([for (var i = 0; i < 500; i++) '${' ' * i}if x:'].join('\n'));
    });
  });

  group('in the editor', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const theme = EditorSyntaxTheme.everforestDark;

    Color? colorAt(TextSpan span, int offset) {
      Color? found;
      var at = 0;
      void visit(TextSpan span, Color? inherited) {
        final color = span.style?.color ?? inherited;
        final length = span.text?.length ?? 0;
        if (at <= offset && offset < at + length) found = color;
        at += length;
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child as TextSpan, color);
        }
      }

      visit(span, null);
      return found;
    }

    test('a new definition recolors the lines that use it', () async {
      final registry = TextMateHighlighterRegistry.createForTests();
      await registry.initialize();
      final highlighter = registry.highlighterFor('python')!;
      Color? call(String code) =>
          colorAt(highlighter.buildTextSpan(code), code.indexOf('greet('));

      expect(call('x = 1\ngreet("Ann")'), theme.foreground);
      expect(call('greet = 1\ngreet("Ann")'), theme.variable);
      expect(highlighter.linesRetokenized, lessThan(3));
      expect(call('from x import greet\ngreet("Ann")'), theme.function);
    });

    testWidgets('regions know what the others define', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester
          .runAsync(TextMateHighlighterRegistry.instance.initialize);
      final key = GlobalKey<EditorState>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Editor(
            key: key,
            defaultLanguage: 'python',
            defaultValue: 'def greet(): pass\n\ngreet()\nmine()',
            path: 'names.py',
            options: EditorOptions(
              regionOptions: EditorRegionOptions(start: 1, end: 3),
            ),
          ),
        ),
      ));
      await settleEditor(tester);
      final state = key.currentState!;

      Color? colorOf(TextEditingController controller, String name) {
        final field = find.byWidgetPredicate(
            (w) => w is EditableText && w.controller == controller);
        final span = tester
            .state<EditableTextState>(field)
            .renderEditable
            .text! as TextSpan;
        return colorAt(span, controller.text.indexOf(name));
      }

      final after = state.afterController;
      expect(after.text, contains('greet()'));
      expect(colorOf(after, 'greet'), theme.function);
      expect(colorOf(after, 'mine'), theme.foreground);

      state.inController.text = 'def mine(): pass';
      await tester.pump();
      expect(colorOf(after, 'mine'), theme.function);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  });
}
