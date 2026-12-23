/// Proves the two things `IncrementalHighlighter` exists for: it never
/// disagrees with a plain from-scratch retokenize of the same text, and an
/// edit only costs re-tokenizing the lines that could plausibly have
/// changed -- not the whole document.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_ide/editor/editor_syntax_theme.dart';
import 'package:phone_ide/highlighting/engine/compiled_grammar.dart';
import 'package:phone_ide/highlighting/engine/grammar.dart';
import 'package:phone_ide/highlighting/engine/incremental_highlighter.dart';

CompiledGrammar _loadJs() {
  final json =
      jsonDecode(File('assets/grammars/javascript.json').readAsStringSync()) as Map<String, Object?>;
  late final CompiledGrammar compiled;
  compiled = CompiledGrammar.compile(Grammar.fromJson(json), _SelfRepository(() => compiled));
  return compiled;
}

class _SelfRepository implements GrammarRepository {
  _SelfRepository(this._self);
  final CompiledGrammar Function() _self;
  @override
  CompiledGrammar? byScopeName(String scopeName) =>
      scopeName == _self().scopeName ? _self() : null;
}

/// Flattens a built [TextSpan] into (text, color) runs, so two highlighters'
/// output can be compared for equality regardless of how each one happened
/// to chunk its spans.
List<(String, Color?)> _runs(TextSpan span, [Color? inherited]) {
  final color = span.style?.color ?? inherited;
  final out = <(String, Color?)>[];
  if (span.text != null) out.add((span.text!, color));
  for (final child in span.children ?? const <InlineSpan>[]) {
    if (child is TextSpan) out.addAll(_runs(child, color));
  }
  return out;
}

void main() {
  test('a single-line edit with no multi-line side effect only '
      're-tokenizes from that line, reusing everything after', () {
    final highlighter = IncrementalHighlighter(_loadJs());
    const lines = [
      'const a = 1;',
      'const b = 2;',
      'const c = 3;',
      'const d = 4;',
      'const e = 5;',
    ];
    highlighter.buildTextSpan(lines.join('\n'));
    expect(highlighter.linesRetokenized, lines.length,
        reason: 'the first call has nothing cached yet');

    final edited = [...lines];
    edited[2] = 'const c = 300;';
    highlighter.buildTextSpan(edited.join('\n'));

    // Lines 0-1 are untouched (never reached). Line 2 is re-tokenized, and
    // so is line 3 -- its text is unchanged, but re-tokenizing it is the
    // only way to confirm its end state still matches what was cached, at
    // which point line 4 (and in a bigger document, everything after it)
    // is known to be identical and gets reused.
    expect(highlighter.linesRetokenized, 2);
  });

  test('editing a line deep in a large document costs that line, not the '
      'whole document', () {
    final highlighter = IncrementalHighlighter(_loadJs());
    final lines = [for (var i = 0; i < 500; i++) 'const line$i = $i;'];
    highlighter.buildTextSpan(lines.join('\n'));

    final edited = [...lines];
    edited[400] = 'const line400 = 999999;';
    highlighter.buildTextSpan(edited.join('\n'));

    expect(highlighter.linesRetokenized, lessThan(10));
  });

  test('opening a multi-line comment forces re-tokenizing through the rest '
      'of the document, and the output reflects it', () {
    final highlighter = IncrementalHighlighter(_loadJs());
    const lines = [
      'const a = 1;',
      'const b = 2;',
      'const c = 3;',
    ];
    highlighter.buildTextSpan(lines.join('\n'));

    final edited = [...lines];
    edited[0] = 'const a = 1; /* now a comment starts';
    final span = highlighter.buildTextSpan(edited.join('\n'));

    // Every line from the edit onward had to be re-tokenized: the comment's
    // open state propagates all the way to the end of the document.
    expect(highlighter.linesRetokenized, edited.length);

    final runs = _runs(span);
    final commentRun = runs.firstWhere((r) => r.$1.contains('const c'));
    expect(commentRun.$2, EditorSyntaxTheme.everforestDark.comment,
        reason: 'line c is now inside the open block comment');
  });

  test('closing a previously open multi-line comment stops the leak and '
      'reuses the tail again', () {
    final highlighter = IncrementalHighlighter(_loadJs());
    const opened = [
      'const a = 1; /* a comment',
      'const b = 2;',
      'const c = 3;',
    ];
    highlighter.buildTextSpan(opened.join('\n'));

    final closed = [...opened];
    closed[0] = 'const a = 1; /* a comment */';
    final span = highlighter.buildTextSpan(closed.join('\n'));

    final runs = _runs(span);
    final numberRun = runs.firstWhere((r) => r.$1 == '2');
    expect(numberRun.$2, isNot(EditorSyntaxTheme.everforestDark.comment),
        reason: 'line b is code again, not still inside the comment');
  });

  test('incremental output always matches a from-scratch retokenize of the '
      'same final text, across a sequence of edits', () {
    final incremental = IncrementalHighlighter(_loadJs());
    final steps = <String>[
      'const a = 1;',
      'const a = 1;\nconst b = "two";',
      'const a = 1;\nconst b = "two"; /* starts a comment',
      'const a = 1;\nconst b = "two"; /* starts a comment\nstill inside it',
      'const a = 1;\nconst b = "two"; /* closes it */\nconsole.log(a, b);',
    ];

    for (final text in steps) {
      final incrementalSpan = incremental.buildTextSpan(text);
      final freshSpan = IncrementalHighlighter(_loadJs()).buildTextSpan(text);

      expect(incrementalSpan.toPlainText(), text);
      expect(_runs(incrementalSpan), _runs(freshSpan),
          reason: 'incremental and from-scratch highlighting must agree for:\n$text');
    }
  });

  test('two unrelated edits in the same call are both reflected, not just '
      'the one nearest the start', () {
    // A single buildTextSpan call can carry more than one changed region --
    // a paste, a future find-and-replace, or any caller that sets the full
    // text in one go rather than one keystroke at a time. The line between
    // the two edits below is untouched and happens to re-sync the
    // tokenizer's state, which used to be (wrongly) treated as proof that
    // everything after it, including the second edit, was unchanged too.
    final highlighter = IncrementalHighlighter(_loadJs());
    final lines = [for (var i = 0; i < 30; i++) 'const line$i = $i;'];
    highlighter.buildTextSpan(lines.join('\n'));

    final edited = [...lines];
    edited[2] = '${edited[2]} // now a comment';
    edited[25] = 'z';
    final span = highlighter.buildTextSpan(edited.join('\n'));

    expect(span.toPlainText(), edited.join('\n'));
    final fresh = IncrementalHighlighter(_loadJs()).buildTextSpan(edited.join('\n'));
    expect(_runs(span), _runs(fresh));
  });

  test('a line inserted before an unrelated later edit does not misalign '
      'the reused cache', () {
    final highlighter = IncrementalHighlighter(_loadJs());
    final lines = [for (var i = 0; i < 30; i++) 'const line$i = $i;'];
    highlighter.buildTextSpan(lines.join('\n'));

    final edited = [...lines];
    edited.insert(2, 'const inserted = true;');
    edited[26] = 'z'; // originally line 25's position, now shifted by one
    final span = highlighter.buildTextSpan(edited.join('\n'));

    expect(span.toPlainText(), edited.join('\n'));
    final fresh = IncrementalHighlighter(_loadJs()).buildTextSpan(edited.join('\n'));
    expect(_runs(span), _runs(fresh));
  });

  test('re-running buildTextSpan with identical text costs nothing', () {
    final highlighter = IncrementalHighlighter(_loadJs());
    const text = 'const a = 1;\nconst b = 2;';
    highlighter.buildTextSpan(text);
    highlighter.buildTextSpan(text);
    expect(highlighter.linesRetokenized, 0);
  });
}
