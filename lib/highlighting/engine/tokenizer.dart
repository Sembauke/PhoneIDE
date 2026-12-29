/// Tokenizes one line of text against a [CompiledGrammar], starting from and
/// producing a [TokenizerState]: the stack of still-open `begin`/`end`
/// regions. Passing the previous line's end state as the next line's start
/// state is what makes `IncrementalHighlighter` able to resume mid-document
/// instead of re-tokenizing the whole buffer; see that file for the caching
/// layer built on top of this.
///
/// Patterns only ever match within a single line (as in all TextMate
/// grammars: `match` is inherently single-line, and only `begin`/`end` spans
/// lines, by carrying this state forward). A regex is asked to find its
/// *next* match from the current position rather than retried at every
/// character, so a long stretch with no interesting syntax costs one search
/// per candidate pattern, not one per character.
library;

import 'backreferences.dart';
import 'capture_offsets.dart';
import 'compiled_grammar.dart';
import 'search_anchor.dart';

/// A safety net against a pathological (or malformed) grammar whose rules
/// can enter each other with zero width forever; no real grammar among
/// this project's six nests this deep.
const _maxFrameDepth = 200;

/// One token: a half-open `[start, end)` range of a line and the scopes
/// that apply to it, outermost first.
class Token {
  const Token(this.start, this.end, this.scopes);

  final int start;
  final int end;
  final List<String> scopes;
}

/// One still-open `begin`/`end` region, carried in a [TokenizerState].
class Frame {
  const Frame({
    required this.leaf,
    required this.endRegex,
    required this.endPatternKey,
    required this.scopeName,
    required this.contentScopeName,
    required this.anchorPosition,
  });

  final CompiledBeginEnd leaf;
  final RegExp? endRegex;

  /// The resolved `end` pattern's source text, used for [Frame] equality
  /// instead of [endRegex] itself: two [RegExp]s compiled from identical
  /// source are different objects, but should be treated as the same state.
  final String endPatternKey;
  final String? scopeName;
  final String? contentScopeName;

  /// Where this region's own `begin` match ended, i.e. what `\G` resolves
  /// to for its `end` pattern and its own nested patterns (see
  /// `search_anchor.dart`). Null once carried into a later line than the
  /// one this region was entered on, since `\G` only means anything within
  /// the single-line scan that entered it -- see [TokenizerState.frames]'s
  /// use at the top of [tokenizeLine].
  final int? anchorPosition;

  Frame _withAnchorPosition(int? anchorPosition) => Frame(
        leaf: leaf,
        endRegex: endRegex,
        endPatternKey: endPatternKey,
        scopeName: scopeName,
        contentScopeName: contentScopeName,
        anchorPosition: anchorPosition,
      );

  @override
  bool operator ==(Object other) =>
      other is Frame &&
      identical(leaf, other.leaf) &&
      endPatternKey == other.endPatternKey &&
      scopeName == other.scopeName &&
      contentScopeName == other.contentScopeName;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(leaf), endPatternKey, scopeName, contentScopeName);
}

/// The tokenizer's state at a point between lines: which `begin`/`end`
/// regions are still open. Two states compare equal when resuming from
/// either would tokenize the rest of the document identically, which is
/// what lets `IncrementalHighlighter` stop re-tokenizing early.
class TokenizerState {
  const TokenizerState(this.frames);

  static const empty = TokenizerState([]);

  final List<Frame> frames;

  @override
  bool operator ==(Object other) {
    if (other is! TokenizerState) return false;
    if (identical(this, other)) return true;
    if (frames.length != other.frames.length) return false;
    for (var i = 0; i < frames.length; i++) {
      if (frames[i] != other.frames[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(frames);
}

class LineTokenizeResult {
  const LineTokenizeResult(this.tokens, this.endState);

  final List<Token> tokens;
  final TokenizerState endState;
}

LineTokenizeResult tokenizeLine(
  CompiledGrammar grammar,
  String line,
  TokenizerState startState,
) {
  // `\G` only ever means "where the region that's using it was entered",
  // for the single-line scan that entered it (see search_anchor.dart): a
  // frame carried in from an earlier line had its own anchor position in
  // that line's coordinates, which can't mean anything on this one.
  final frames = [
    for (final frame in startState.frames)
      frame.anchorPosition == null ? frame : frame._withAnchorPosition(null),
  ];
  final tokens = <Token>[];
  var pos = 0;

  // Grammars routinely use a literal `\n` (or `$`) in an `end` pattern to
  // mean "to the end of the line" -- a plain single-line comment is exactly
  // this (`end: '\n'`). Since a line here never contains its own newline
  // (`IncrementalHighlighter` splits on it), such a pattern could otherwise
  // never match and its region would never close, leaking into every line
  // after it. Scanning against the real line plus one synthetic `\n` lets
  // those patterns match as intended; [realLength] clamps every emitted
  // token back to the text that's actually there, after the loop.
  final scanLine = '$line\n';
  final realLength = line.length;

  while (pos <= realLength) {
    final enclosingScopes = _scopesOf(frames);
    final activeFrame = frames.isEmpty ? null : frames.last;
    final candidates = activeFrame == null ? grammar.topLevel : activeFrame.leaf.nested;
    final found = _findEarliestMatch(
      scanLine,
      pos,
      candidates,
      activeFrame?.endRegex,
      activeFrame?.leaf.endAnchor ?? SearchAnchor.none,
      activeFrame?.anchorPosition,
    );

    if (found == null) {
      if (pos < realLength) tokens.add(Token(pos, realLength, enclosingScopes));
      break;
    }

    if (found.start > pos) {
      tokens.add(Token(pos, found.start, enclosingScopes));
    }

    if (found.isEnd) {
      // A zero-width `end` (a lookahead, as CSS's selector/property regions
      // use to stop without consuming what follows) can't loop forever
      // here even without forcing `pos` forward: popping shrinks the
      // frame stack, so this can only repeat a bounded number of times.
      final frame = frames.removeLast();
      _emitCaptures(
        tokens,
        found.match,
        frame.scopeName,
        frame.leaf.endCaptures,
        frame.leaf.endGroupParents,
        _scopesOf(frames),
      );
      pos = found.match.end;
    } else if (found.leaf is CompiledMatch) {
      final leaf = found.leaf as CompiledMatch;
      _emitCaptures(
        tokens,
        found.match,
        leaf.rule.scopeName,
        leaf.captures,
        leaf.groupParents,
        enclosingScopes,
      );
      pos = found.match.end;
      // Unlike begin/end, nothing changes the matching context here: a
      // zero-width match rule would otherwise match identically forever.
      if (pos <= found.start) pos = found.start + 1;
    } else {
      final leaf = found.leaf as CompiledBeginEnd;
      final rule = leaf.rule;
      final resolvedScopeName = _resolveName(rule.scopeName, found.match);
      final resolvedContentScopeName = _resolveName(rule.contentScopeName, found.match);
      _emitCaptures(
        tokens,
        found.match,
        resolvedScopeName,
        leaf.beginCaptures,
        leaf.beginGroupParents,
        enclosingScopes,
      );

      final RegExp? endRegex;
      final String endPatternKey;
      if (leaf.staticEndPattern != null) {
        endRegex = leaf.staticEndPattern;
        endPatternKey = leaf.endPatternSource;
      } else {
        endPatternKey = substituteBackreferences(leaf.endPatternSource, found.match);
        endRegex = resolveBackreferencedPattern(
          leaf.endPatternSource,
          found.match,
          caseSensitive: leaf.endCaseSensitive,
          unicode: leaf.endUnicode,
        );
      }
      // A zero-width `begin` (CSS again: selectors/properties start with a
      // lookahead) is fine on its own, since the pushed frame's own nested
      // patterns take over next iteration under a different context. Only
      // a grammar whose rules can enter each other with no width at all,
      // forever, needs stopping: cap the depth rather than forcing `pos`
      // forward, which would otherwise skip real content (the bug this
      // comment is guarding against was exactly that).
      if (frames.length >= _maxFrameDepth) {
        if (pos < realLength) tokens.add(Token(pos, realLength, enclosingScopes));
        pos = realLength + 1;
        break;
      }
      frames.add(Frame(
        leaf: leaf,
        endRegex: endRegex,
        endPatternKey: endPatternKey,
        scopeName: resolvedScopeName,
        contentScopeName: resolvedContentScopeName,
        anchorPosition: found.match.end,
      ));
      pos = found.match.end;
    }
  }

  final clamped = <Token>[];
  for (final token in tokens) {
    if (token.start >= realLength) continue;
    final end = token.end > realLength ? realLength : token.end;
    if (end <= token.start) continue;
    clamped.add(end == token.end ? token : Token(token.start, end, token.scopes));
  }

  return LineTokenizeResult(clamped, TokenizerState(frames));
}

List<String> _scopesOf(List<Frame> frames) => [
      for (final frame in frames) ...[
        ..._scopeParts(frame.scopeName),
        ..._scopeParts(frame.contentScopeName),
      ],
    ];

/// A grammar's `name`/`contentName` can list more than one scope,
/// space-separated (e.g. MagicPython's base-class rule applies both
/// `entity.other.inherited-class` and `variable.parameter.class` to the
/// same span), all applying to the same span at once rather than one
/// nesting inside the other. Splitting them into separate scope stack
/// entries, in the order written, is what real TextMate engines do, and
/// is what lets a theme's rule for either one match; written order
/// matters, since the last one becomes the innermost/most-specific entry
/// theme resolution checks first.
Iterable<String> _scopeParts(String? name) sync* {
  if (name == null) return;
  for (final part in name.split(' ')) {
    if (part.isNotEmpty) yield part;
  }
}

class _Found {
  const _Found(this.start, this.isEnd, this.leaf, this.match);

  final int start;
  final bool isEnd;
  final CompiledLeaf? leaf;
  final RegExpMatch match;
}

_Found? _findEarliestMatch(
  String line,
  int pos,
  List<CompiledLeaf> candidates,
  RegExp? endPattern,
  SearchAnchor endAnchor,
  int? anchorPosition,
) {
  RegExpMatch? bestMatch;
  CompiledLeaf? bestLeaf;
  var bestIsEnd = false;

  void consider(RegExp? pattern, SearchAnchor anchor, CompiledLeaf? leaf, bool isEnd) {
    final match = searchAnchored(pattern, anchor, line, pos, anchorPosition);
    if (match == null) return;
    final current = bestMatch;
    if (current == null ||
        match.start < current.start ||
        (match.start == current.start && isEnd && !bestIsEnd)) {
      bestMatch = match;
      bestLeaf = leaf;
      bestIsEnd = isEnd;
    }
  }

  consider(endPattern, endAnchor, null, true);
  for (final leaf in candidates) {
    // Nothing can match earlier than the scan position itself, and (per
    // consider's own tie-break rule) a later non-end candidate tying at
    // the same position as an already-found match never replaces it
    // either -- so once a match sits at exactly pos, every remaining
    // candidate's answer is already decided and evaluating it is pure
    // waste. For a grammar with many candidate patterns (TypeScript's
    // hundreds, next to JavaScript's dozens) and a long run of text that
    // most of them don't otherwise match anywhere nearby, skipping that
    // waste is the difference between a line costing roughly what its
    // first few relevant patterns cost, instead of what *every* candidate
    // costs.
    if (bestMatch != null && bestMatch!.start == pos) break;
    switch (leaf) {
      case CompiledMatch(:final pattern):
        consider(pattern.regex, pattern.anchor, leaf, false);
      case CompiledBeginEnd(:final beginPattern):
        consider(beginPattern.regex, beginPattern.anchor, leaf, false);
    }
  }

  final match = bestMatch;
  if (match == null) return null;
  return _Found(match.start, bestIsEnd, bestLeaf, match);
}

String? _resolveName(String? name, RegExpMatch match) {
  if (name == null) return null;
  return hasScopeInterpolation(name) ? resolveScopeInterpolation(name, match) : name;
}

/// Emits tokens for [match]: [ruleScopeName] applies to the whole match (a
/// `match` rule's own `name`, or a `begin`/`end` rule's `name` for its
/// opening/closing delimiter), and [captures] layers further-scoped
/// sub-ranges on top, nested correctly since regex capture groups are
/// always either nested or disjoint within their match, never partially
/// overlapping.
void _emitCaptures(
  List<Token> out,
  RegExpMatch match,
  String? ruleScopeName,
  Map<int, CompiledCapture>? captures,
  Map<int, int> groupParents,
  List<String> enclosingScopes,
) {
  final baseScopes = [
    ...enclosingScopes,
    ..._scopeParts(ruleScopeName),
  ];

  if (captures == null || captures.isEmpty) {
    if (match.end > match.start) out.add(Token(match.start, match.end, baseScopes));
    return;
  }

  final offsets = resolveGroupOffsets(match, groupParents);
  final spans = <({int start, int end, String? scopeName})>[];
  for (final entry in captures.entries) {
    if (entry.key == 0) continue;
    final span = offsets[entry.key];
    if (span == null) continue;
    spans.add((start: span.start, end: span.end, scopeName: entry.value.scopeName));
  }
  spans.sort((a, b) {
    if (a.start != b.start) return a.start.compareTo(b.start);
    return b.end.compareTo(a.end);
  });

  final rootScopes = [
    ...baseScopes,
    ..._scopeParts(captures[0]?.scopeName),
  ];

  if (spans.isEmpty) {
    if (match.end > match.start) out.add(Token(match.start, match.end, rootScopes));
    return;
  }

  final stack = <({int end, List<String> scopes})>[
    (end: match.end, scopes: rootScopes),
  ];
  var pos = match.start;
  for (final span in spans) {
    while (stack.length > 1 && stack.last.end <= span.start) {
      final closed = stack.removeLast();
      if (pos < closed.end) out.add(Token(pos, closed.end, closed.scopes));
      pos = closed.end;
    }
    if (span.start > pos) {
      out.add(Token(pos, span.start, stack.last.scopes));
      pos = span.start;
    }
    final childScopes = [
      ...stack.last.scopes,
      ..._scopeParts(span.scopeName),
    ];
    stack.add((end: span.end, scopes: childScopes));
  }
  while (stack.length > 1) {
    final closed = stack.removeLast();
    if (pos < closed.end) out.add(Token(pos, closed.end, closed.scopes));
    pos = closed.end;
  }
  if (pos < match.end) out.add(Token(pos, match.end, rootScopes));
}
