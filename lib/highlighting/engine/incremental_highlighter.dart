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
///
/// Languages with names get one more step: the files in `names/` read the whole
/// document to find out what each name in it stands for, which a grammar can't
/// tell.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'compiled_grammar.dart';
import 'names/javascript_names.dart';
import 'names/name_kind.dart';
import 'names/python_names.dart';
import 'scope_theme.dart';
import 'tokenizer.dart';
import '../../editor/editor_syntax_theme.dart';

class IncrementalHighlighter {
  IncrementalHighlighter(this.grammar, {this.isTypeScript = false});

  final CompiledGrammar grammar;

  /// Whether this is TypeScript or TSX. JSX has the grammar of TSX, so that
  /// can't tell.
  final bool isTypeScript;

  List<String> _lines = const [];
  List<List<Token>> _tokensByLine = const [];
  List<TokenizerState> _endStatesByLine = const [];

  /// One rendered [TextSpan] per line (its own content only, no trailing
  /// newline -- see [buildTextSpan]), built lazily and kept in step with
  /// [_tokensByLine]: null marks a line whose span hasn't been built yet
  /// for the current theme, either because its tokens just changed (see
  /// [_update]) or because [_spansTheme] no longer matches (see
  /// [buildTextSpan]). A line is also rebuilt when the [LineNames] it was
  /// built with have changed. Rebuilding a span from already-known tokens is just
  /// a handful of substring calls, far cheaper than tokenizing, but doing
  /// it for every line on every call was still the dominant cost for a
  /// small edit in a large document -- this cache is what makes rendering
  /// scale with what changed rather than with the document's total size.
  List<(TextSpan, LineNames)?> _spansByLine = const [];
  EditorSyntaxTheme? _spansTheme;
  TextSpan? _newlineSpan;

  /// For a document that is edited in parts, the lines above and below this
  /// one, or null if there are none. What is written there counts here too: a
  /// comment or a `<script>` that starts above goes on here, and the names that
  /// are defined there are known.
  String? textBefore;
  String? textAfter;

  late final bool _isPython = grammar.scopeName == 'source.python';
  late final bool _hasJavaScript =
      const {'source.js', 'source.ts', 'source.tsx'}
              .contains(grammar.scopeName) ||
          grammar.scopeName.startsWith('text.html');
  List<LineNames> _namesByLine = const [];
  String? _namesSource;

  /// How many lines the most recent [buildTextSpan] call actually ran
  /// through [tokenizeLine], rather than reusing from cache -- exposed so
  /// callers (and this engine's own tests) can confirm an edit only costs
  /// re-tokenizing the lines it could plausibly have changed, not the whole
  /// document.
  int linesRetokenized = 0;

  String _documentWith(String text) => [
        if (textBefore != null) textBefore!,
        text,
        if (textAfter != null) textAfter!,
      ].join('\n');

  /// The tokens of every line of the document that [text] is a part of, and
  /// which of those lines it starts at. [buildTextSpan] reuses them.
  ({List<String> lines, List<List<Token>> tokens, int firstLine}) tokenize(
      String text) {
    _update(_documentWith(text));
    return (
      lines: _lines,
      tokens: _tokensByLine,
      firstLine: textBefore == null ? 0 : '\n'.allMatches(textBefore!).length + 1,
    );
  }

  /// Re-tokenizes only what changed in [text] since the last call, then
  /// builds a [TextSpan] coloring it per [syntaxTheme] (defaulting to
  /// [EditorSyntaxTheme.everforestDark] if not given). [style] carries
  /// whatever non-color styling (font, size) the caller wants; only the
  /// outermost span needs it, since [TextSpan] inherits unset style fields
  /// from its ancestors.
  TextSpan buildTextSpan(String text, {TextStyle? style, EditorSyntaxTheme? syntaxTheme}) {
    final before = textBefore == null ? '' : '$textBefore\n';
    final document = _documentWith(text);
    _update(document);
    final first = '\n'.allMatches(before).length;
    final last = first + '\n'.allMatches(text).length;
    final theme = syntaxTheme ?? EditorSyntaxTheme.everforestDark;

    if (_spansTheme != theme) {
      // Every cached span's colors were resolved against the previous
      // theme, so none of them are safe to reuse -- but the tokens that
      // drive them are theme-independent and still valid, so this rebuilds
      // every line's rendering without re-tokenizing any of them.
      _spansByLine = List.filled(_lines.length, null);
      _newlineSpan = TextSpan(text: '\n', style: TextStyle(color: theme.foreground));
      _spansTheme = theme;
    }

    _updateNames(document);
    for (var i = first; i <= last; i++) {
      final names = i < _namesByLine.length ? _namesByLine[i] : const <int>[];
      final built = _spansByLine[i];
      if (built == null || !listEquals(built.$2, names)) {
        _spansByLine[i] =
            (_buildLineSpan(_lines[i], _tokensByLine[i], names, theme), names);
      }
    }

    final children = <TextSpan>[];
    for (var i = first; i <= last; i++) {
      children.add(_spansByLine[i]!.$1);
      if (i < last) children.add(_newlineSpan!);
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
  ///
  /// What is known about a name in [names] goes before what the grammar says.
  TextSpan _buildLineSpan(String line, List<Token> tokens, LineNames names,
      EditorSyntaxTheme theme) {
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

    var name = 0;
    void appendRange(int start, int end, List<String> scopes) {
      var at = start;
      while (name < names.length && names[name] < end) {
        final nameEnd = names[name + 1];
        final color =
            colorForName(NameKind.values[names[name + 2]], theme);
        final from = names[name] > at ? names[name] : at;
        final to = nameEnd < end ? nameEnd : end;
        if (color != null && to > from) {
          final before = line.substring(at, from);
          append(before, colorForToken(before, scopes, theme));
          append(line.substring(from, to), color);
          at = to;
        }
        if (nameEnd > end) break;
        name += 3;
      }
      final rest = line.substring(at, end);
      append(rest, colorForToken(rest, scopes, theme));
    }

    var cursor = 0;
    for (final token in tokens) {
      if (token.start > cursor) appendRange(cursor, token.start, const []);
      appendRange(token.start, token.end, token.scopes);
      cursor = token.end;
    }
    if (cursor < line.length) appendRange(cursor, line.length, const []);
    flush();

    return TextSpan(children: children);
  }

  /// Looks up what the names in [document] stand for.
  void _updateNames(String document) {
    if (document == _namesSource) return;
    _namesSource = document;
    if (_hasJavaScript) {
      _namesByLine = javaScriptNames(_lines, _tokensByLine,
          isTypeScript: isTypeScript);
    } else if (_isPython) {
      _namesByLine = _splitByLine(pythonNames(document));
    }
  }

  List<LineNames> _splitByLine(NamesInText names) {
    final byLine = <LineNames>[];
    var next = 0;
    var start = 0;
    for (final line in _lines) {
      final end = start + line.length;
      final first = next;
      while (next < names.length && names.starts[next] < end) {
        next++;
      }
      byLine.add(first == next
          ? const []
          : [
              for (var i = first; i < next; i++) ...[
                names.starts[i] - start,
                names.ends[i] - start,
                names.kinds[i].index,
              ],
            ]);
      start = end + 1;
    }
    return byLine;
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
    final newSpans = [..._spansByLine.take(firstChanged)];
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
