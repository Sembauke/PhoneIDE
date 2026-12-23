/// Keeps one grammar's tokenization of one document incrementally up to
/// date: on each call, only the lines from the first one that actually
/// changed are re-tokenized, stopping as soon as a re-tokenized line's end
/// state matches what it cached for that same line last time (everything
/// after is then provably identical, since `tokenizeLine` is a pure
/// function of a line's text and its start state). An edit near the start
/// of a huge file costs re-tokenizing a handful of lines, not the whole
/// document.
///
/// One instance should back one editable region (`TextEditingControllerIDE`
/// owns its own), since the cache only make sense for a single, evolving
/// document: unrelated text would simply invalidate the whole cache on the
/// first call, which is correct but pointless.
library;

import 'package:flutter/material.dart';

import 'compiled_grammar.dart';
import 'scope_theme.dart';
import 'tokenizer.dart';
import '../../editor/editor_syntax_theme.dart';

class IncrementalHighlighter {
  IncrementalHighlighter(this.grammar);

  final CompiledGrammar grammar;

  List<String> _lines = const [];
  List<List<Token>> _tokensByLine = const [];
  List<TokenizerState> _endStatesByLine = const [];

  /// One rendered [TextSpan] per line (its own content only, no trailing
  /// newline -- see [buildTextSpan]), built lazily and kept in step with
  /// [_tokensByLine]: null marks a line whose span hasn't been built yet
  /// for the current theme, either because its tokens just changed (see
  /// [_update]) or because [_spansTheme] no longer matches (see
  /// [buildTextSpan]). Rebuilding a span from already-known tokens is just
  /// a handful of substring calls, far cheaper than tokenizing, but doing
  /// it for every line on every call was still the dominant cost for a
  /// small edit in a large document -- this cache is what makes rendering
  /// scale with what changed rather than with the document's total size.
  List<TextSpan?> _spansByLine = const [];
  EditorSyntaxTheme? _spansTheme;
  TextSpan? _newlineSpan;

  /// How many lines the most recent [buildTextSpan] call actually ran
  /// through [tokenizeLine], rather than reusing from cache -- exposed so
  /// callers (and this engine's own tests) can confirm an edit only costs
  /// re-tokenizing the lines it could plausibly have changed, not the whole
  /// document.
  int linesRetokenized = 0;

  /// Re-tokenizes only what changed in [text] since the last call, then
  /// builds a [TextSpan] coloring it per [syntaxTheme] (defaulting to
  /// [EditorSyntaxTheme.everforestDark] if not given). [style] carries
  /// whatever non-color styling (font, size) the caller wants; only the
  /// outermost span needs it, since [TextSpan] inherits unset style fields
  /// from its ancestors.
  TextSpan buildTextSpan(String text, {TextStyle? style, EditorSyntaxTheme? syntaxTheme}) {
    _update(text);
    final theme = syntaxTheme ?? EditorSyntaxTheme.everforestDark;

    if (_spansTheme != theme) {
      // Every cached span's colors were resolved against the previous
      // theme, so none of them are safe to reuse -- but the tokens that
      // drive them are theme-independent and still valid, so this rebuilds
      // every line's rendering without re-tokenizing any of them.
      _spansByLine = List<TextSpan?>.filled(_lines.length, null);
      _newlineSpan = TextSpan(text: '\n', style: TextStyle(color: theme.foreground));
      _spansTheme = theme;
    }

    for (var i = 0; i < _lines.length; i++) {
      _spansByLine[i] ??= _buildLineSpan(_lines[i], _tokensByLine[i], theme);
    }

    final children = <TextSpan>[];
    for (var i = 0; i < _spansByLine.length; i++) {
      children.add(_spansByLine[i]!);
      if (i < _spansByLine.length - 1) children.add(_newlineSpan!);
    }

    return TextSpan(style: style, children: children);
  }

  /// Builds one line's own span: its tokens' colors, with adjacent
  /// same-colored runs (most often a token right next to a same-colored
  /// neighbor, like a comment's `//` delimiter next to its body) coalesced
  /// into one child rather than one per token, for fewer, smaller widgets
  /// with no visible difference. Stops at the line's own end -- unlike a
  /// single document-wide pass, there's no neighboring line's text here to
  /// coalesce into, which costs a (deliberately -- see [_spansByLine]'s
  /// doc) separate, shared newline span between lines instead.
  TextSpan _buildLineSpan(String line, List<Token> tokens, EditorSyntaxTheme theme) {
    final children = <TextSpan>[];
    Color? pendingColor;
    final pendingText = StringBuffer();
    void flush() {
      if (pendingText.isEmpty) return;
      children.add(TextSpan(text: pendingText.toString(), style: TextStyle(color: pendingColor)));
      pendingText.clear();
    }

    void append(String chunk, Color color) {
      if (chunk.isEmpty) return;
      if (pendingColor != null && pendingColor != color) flush();
      pendingColor = color;
      pendingText.write(chunk);
    }

    var cursor = 0;
    for (final token in tokens) {
      if (token.start > cursor) {
        append(line.substring(cursor, token.start), theme.foreground);
      }
      final tokenText = line.substring(token.start, token.end);
      append(tokenText, colorForToken(tokenText, token.scopes, theme));
      cursor = token.end;
    }
    if (cursor < line.length) {
      append(line.substring(cursor), theme.foreground);
    }
    flush();

    return TextSpan(children: children);
  }

  void _update(String text) {
    final newLines = text.split('\n');

    var firstChanged = 0;
    final commonLength =
        newLines.length < _lines.length ? newLines.length : _lines.length;
    while (firstChanged < commonLength && newLines[firstChanged] == _lines[firstChanged]) {
      firstChanged++;
    }

    if (firstChanged == newLines.length && newLines.length == _lines.length) {
      // Identical text: nothing to do.
      linesRetokenized = 0;
      return;
    }

    // The longest run of lines, counted from the end and not overlapping
    // the changed prefix above, whose text is identical between the old
    // and new line arrays. A single edit (the overwhelming common case)
    // touches one contiguous stretch, so this is cheap: it only has to
    // walk as many lines as separate the edit from the end of the
    // document. It exists so the reuse check below can tell "the rest of
    // the document is untouched" from "this one line happens to read the
    // same as whatever used to sit at this same index" -- the latter is
    // not enough on its own (see oldIndexFor), and conflating them was a
    // real bug: two edits in one call (e.g. a paste or a future
    // find-and-replace, not just plain typing) could make an untouched
    // line in between look like a safe stopping point, reusing a cached
    // tail that didn't actually match the second edit still ahead of it.
    var commonSuffixLen = 0;
    final maxSuffixLen = commonLength - firstChanged;
    while (commonSuffixLen < maxSuffixLen &&
        newLines[newLines.length - 1 - commonSuffixLen] ==
            _lines[_lines.length - 1 - commonSuffixLen]) {
      commonSuffixLen++;
    }
    final suffixStart = newLines.length - commonSuffixLen;
    final lengthDelta = newLines.length - _lines.length;
    int oldIndexFor(int newIndex) => newIndex - lengthDelta;

    final newTokens = <List<Token>>[..._tokensByLine.take(firstChanged)];
    final newEndStates = <TokenizerState>[..._endStatesByLine.take(firstChanged)];
    final newSpans = <TextSpan?>[..._spansByLine.take(firstChanged)];
    var state = firstChanged == 0 ? TokenizerState.empty : newEndStates[firstChanged - 1];

    linesRetokenized = 0;
    var i = firstChanged;
    while (i < newLines.length) {
      final result = tokenizeLine(grammar, newLines[i], state);
      newTokens.add(result.tokens);
      newEndStates.add(result.endState);
      // Its span depends on the current theme, so it's left to build
      // lazily in buildTextSpan rather than redundantly here (a per-line
      // edit may be re-tokenized several times, e.g. by undo/redo, before
      // its span is ever actually needed for painting).
      newSpans.add(null);
      state = result.endState;
      linesRetokenized++;

      final oldIndex = oldIndexFor(i);
      final matchesCachedSuffix = i >= suffixStart &&
          oldIndex >= 0 &&
          oldIndex < _endStatesByLine.length &&
          result.endState == _endStatesByLine[oldIndex];
      if (matchesCachedSuffix) {
        // This line is inside the verified-identical tail, and tokenizing
        // it just reproduced the same end state it had last time, so (by
        // tokenizeLine being a pure function of text and start state)
        // every line after it would too: reuse them instead.
        newTokens.addAll(_tokensByLine.skip(oldIndex + 1));
        newEndStates.addAll(_endStatesByLine.skip(oldIndex + 1));
        newSpans.addAll(_spansByLine.skip(oldIndex + 1));
        break;
      }
      i++;
    }

    _lines = newLines;
    _tokensByLine = newTokens;
    _endStatesByLine = newEndStates;
    _spansByLine = newSpans;
  }
}
