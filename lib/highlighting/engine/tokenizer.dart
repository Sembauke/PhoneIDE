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
import 'grammar.dart';
import 'required_characters.dart';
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
    required this.endPattern,
    required this.endPatternKey,
    required this.scopeName,
    required this.contentScopeName,
    required this.anchorPosition,
    required this.enterPosition,
  });

  final CompiledBeginEnd leaf;
  final AnchoredPattern? endPattern;

  /// The resolved `end` pattern's source text, used for [Frame] equality
  /// instead of [endPattern] itself: two [RegExp]s compiled from identical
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

  /// Where the scan was when this region was entered, to notice rules that
  /// keep opening and closing each other there. Null on later lines, like
  /// [anchorPosition].
  final int? enterPosition;

  Frame _carriedOver() => Frame(
        leaf: leaf,
        endPattern: endPattern,
        endPatternKey: endPatternKey,
        scopeName: scopeName,
        contentScopeName: contentScopeName,
        anchorPosition: null,
        enterPosition: null,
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
      frame.enterPosition == null ? frame : frame._carriedOver(),
  ];

  // Grammars routinely use a literal `\n` (or `$`) in an `end` pattern to
  // mean "to the end of the line" -- a plain single-line comment is exactly
  // this (`end: '\n'`). Since a line here never contains its own newline
  // (`IncrementalHighlighter` splits on it), such a pattern could otherwise
  // never match and its region would never close, leaking into every line
  // after it. Scanning against the real line plus one synthetic `\n` lets
  // those patterns match as intended; [realLength] clamps every emitted
  // token back to the text that's actually there, after the loop.
  final realLength = line.length;
  final tokens = <Token>[];
  _Scanner('$line\n', tokens, grammar.injections).scan(
    start: 0,
    end: realLength,
    rootCandidates: grammar.topLevel,
    rootScopes: const [],
    frames: frames,
  );

  final clamped = <Token>[];
  for (final token in tokens) {
    if (token.start >= realLength) continue;
    // A pattern outside Unicode mode can match half of a surrogate pair.
    // Moving every boundary off the middle of one the same way keeps tokens
    // adjacent, and never splits an emoji into two unpaintable strings.
    final start = codePointBoundary(line, token.start);
    final end = codePointBoundary(
        line, token.end > realLength ? realLength : token.end);
    if (end <= start) continue;
    clamped.add(start == token.start && end == token.end
        ? token
        : Token(start, end, token.scopes));
  }

  return LineTokenizeResult(clamped, TokenizerState(frames));
}

/// How deeply a capture's own patterns can contain captures with patterns.
const _maxCaptureDepth = 8;

/// Scans one line, or the part of one that a capture with patterns of its
/// own covers, appending to [tokens].
class _Scanner {
  _Scanner(this.text, this.tokens, this.injections, {this.captureDepth = 0});

  final String text;
  final List<Token> tokens;
  final List<(Injection, List<CompiledLeaf>)> injections;
  final int captureDepth;

  /// The last search made with each pattern. Where a pattern next matches
  /// depends only on [text], so a match still ahead of the scan position, or
  /// the lack of one, stays the answer as the position moves forward.
  /// Without this, every token would search the whole rest of the line again
  /// with every pattern that isn't in it: quadratic in the line's length.
  final Map<RegExp, RegExpMatch?> _searches = Map.identity();

  late final CharacterSet _characters = CharacterSet.of(text);

  /// Where the `=>` is that ends [text], or -1.
  late final int _finalArrow = () {
    final code = text.trimRight();
    return code.endsWith('=>') ? code.length - 2 : -1;
  }();

  RegExpMatch? _search(AnchoredPattern pattern, int pos, int? anchorPosition) {
    final AnchoredPattern(:regex, :anchor, :regexAtAnchor) = pattern;
    if (regex == null) return null;
    if (pattern.startsAtFinalArrow && pos < _finalArrow) pos = _finalArrow;
    if (anchor == SearchAnchor.exactPosition) {
      return searchAnchored(regex, anchor, text, pos, anchorPosition);
    }
    if (regexAtAnchor != null && pos == anchorPosition) {
      final match = regexAtAnchor.matchAsPrefix(text, pos);
      if (match != null) return match as RegExpMatch;
    }
    if (!_characters.containsAll(pattern.required)) return null;
    final cached = _searches[regex];
    if (cached == null) {
      if (_searches.containsKey(regex)) return null;
    } else if (cached.start > pos ||
        (cached.start == pos &&
            (anchor == SearchAnchor.none || pos != anchorPosition))) {
      return cached;
    }
    final match = searchAnchored(regex, anchor, text, pos, anchorPosition);
    // A search that had to skip its own anchor position would be wrong for
    // another region that isn't anchored there.
    if (anchor == SearchAnchor.none || pos != anchorPosition) {
      _searches[regex] = match;
    }
    return match;
  }

  /// Scans from [start] to [end], updating [frames] with the regions opened
  /// and closed on the way. [rootCandidates] apply while none are open.
  void scan({
    required int start,
    required int end,
    required List<CompiledLeaf> rootCandidates,
    required List<String> rootScopes,
    required List<Frame> frames,
  }) {
    List<String> currentScopes() => [...rootScopes, ..._scopesOf(frames)];
    var pos = start;

    while (pos <= end) {
      final enclosingScopes = currentScopes();
      final activeFrame = frames.isEmpty ? null : frames.last;
      final found = _findNext(pos, end, activeFrame, rootCandidates, enclosingScopes);

      if (found == null) {
        if (pos < end) tokens.add(Token(pos, end, enclosingScopes));
        break;
      }

      if (found.start > pos) {
        tokens.add(Token(pos, found.start, enclosingScopes));
      }
      final matchEnd = codePointBoundary(text, found.match.end);

      if (found.isEnd) {
        final frame = frames.removeLast();
        // A zero-width `end` (a lookahead, as CSS's selector/property regions
        // use to stop without consuming what follows) is fine, unless the
        // region was also entered right here: the same rules would then open
        // and close it forever. Half-typed code does reach that. Give up on
        // the rest of the line, as VS Code's engine does.
        if (matchEnd == pos && frame.enterPosition == pos) {
          frames.add(frame);
          if (pos < end) tokens.add(Token(pos, end, enclosingScopes));
          break;
        }
        _emitCaptures(
          found.match,
          frame.scopeName,
          frame.leaf.endCaptures,
          frame.leaf.endGroupParents,
          currentScopes(),
        );
        pos = matchEnd;
      } else if (found.leaf is CompiledMatch) {
        final leaf = found.leaf as CompiledMatch;
        _emitCaptures(
          found.match,
          _resolveName(leaf.rule.scopeName, found.match),
          leaf.captures,
          leaf.groupParents,
          enclosingScopes,
        );
        // Unlike begin/end, nothing changes the matching context here: a
        // zero-width match rule would otherwise match identically forever.
        pos = matchEnd > found.start
            ? matchEnd
            : codePointBoundary(text, found.start + 1);
      } else {
        final leaf = found.leaf as CompiledBeginEnd;
        final rule = leaf.rule;
        final resolvedScopeName = _resolveName(rule.scopeName, found.match);
        final resolvedContentScopeName =
            _resolveName(rule.contentScopeName, found.match);
        _emitCaptures(
          found.match,
          resolvedScopeName,
          leaf.beginCaptures,
          leaf.beginGroupParents,
          enclosingScopes,
        );

        final AnchoredPattern? endPattern;
        final String endPatternKey;
        if (leaf.staticEndPattern != null) {
          endPattern = leaf.staticEndPattern;
          endPatternKey = leaf.endPatternSource;
        } else {
          endPatternKey =
              substituteBackreferences(leaf.endPatternSource, found.match);
          RegExp? resolve(String source) => resolveBackreferencedPattern(
                source,
                found.match,
                caseSensitive: leaf.endCaseSensitive,
                unicode: leaf.endUnicode,
              );
          final atAnchor = leaf.endPatternSourceAtAnchor;
          endPattern = AnchoredPattern(
            resolve(leaf.endPatternSource),
            leaf.endAnchor,
            regexAtAnchor: atAnchor == null ? null : resolve(atAnchor),
          );
        }
        // A zero-width `begin` (CSS again: selectors/properties start with a
        // lookahead) is fine on its own, since the pushed frame's own nested
        // patterns take over next iteration under a different context. Only
        // rules that enter each other with no width at all, forever, need
        // stopping, rather than forcing `pos` forward, which would otherwise
        // skip real content.
        if (frames.length >= _maxFrameDepth ||
            (matchEnd == pos && _isOpenAt(pos, leaf, frames))) {
          if (matchEnd < end) tokens.add(Token(matchEnd, end, enclosingScopes));
          break;
        }
        frames.add(Frame(
          leaf: leaf,
          endPattern: endPattern,
          endPatternKey: endPatternKey,
          scopeName: resolvedScopeName,
          contentScopeName: resolvedContentScopeName,
          anchorPosition: matchEnd,
          enterPosition: pos,
        ));
        pos = matchEnd;
      }
    }

    // A match can take the line break with it, as the `.` in `x = 3.` does in
    // Python (`(\.)\s*`). What is open may still end right there.
    if (captureDepth > 0 || pos != text.length) return;
    while (frames.isNotEmpty) {
      final Frame(:endPattern, :anchorPosition, :enterPosition) = frames.last;
      if (endPattern == null || enterPosition == pos) return;
      if (_search(endPattern, pos, anchorPosition) == null) return;
      frames.removeLast();
    }
  }

  /// Whether [leaf] is already open among the regions entered at [pos].
  static bool _isOpenAt(int pos, CompiledBeginEnd leaf, List<Frame> frames) {
    for (final frame in frames.reversed) {
      if (frame.enterPosition != pos) return false;
      if (identical(frame.leaf, leaf)) return true;
    }
    return false;
  }

  /// The next match for what is open at [pos], or for an injection if that
  /// has one before it.
  _Found? _findNext(
    int pos,
    int end,
    Frame? activeFrame,
    List<CompiledLeaf> rootCandidates,
    List<String> scopes,
  ) {
    final anchorPosition = activeFrame?.anchorPosition;
    var found = _findEarliestMatch(
      pos,
      activeFrame == null ? rootCandidates : activeFrame.leaf.nested,
      activeFrame?.endPattern,
      anchorPosition,
    );
    for (final (injection, leaves) in injections) {
      if (found != null && found.start == pos) break;
      final injected = _findEarliestMatch(pos, leaves, null, anchorPosition);
      if (injected != null &&
          injected.start < (found?.start ?? end) &&
          injection.appliesTo(scopes)) {
        found = injected;
      }
    }
    return found;
  }

  _Found? _findEarliestMatch(
    int pos,
    List<CompiledLeaf> candidates,
    AnchoredPattern? endPattern,
    int? anchorPosition,
  ) {
    RegExpMatch? bestMatch;
    CompiledLeaf? bestLeaf;
    var bestIsEnd = false;

    void consider(AnchoredPattern pattern, CompiledLeaf? leaf, bool isEnd) {
      final match = _search(pattern, pos, anchorPosition);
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

    if (endPattern != null) consider(endPattern, null, true);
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
          consider(pattern, leaf, false);
        case CompiledBeginEnd(:final beginPattern):
          consider(beginPattern, leaf, false);
      }
    }

    final match = bestMatch;
    if (match == null) return null;
    return _Found(match.start, bestIsEnd, bestLeaf, match);
  }

  /// Emits tokens for [match]: [ruleScopeName] applies to the whole match (a
  /// `match` rule's own `name`, or a `begin`/`end` rule's `name` for its
  /// opening/closing delimiter), and [captures] layers further-scoped
  /// sub-ranges on top, nested correctly since regex capture groups are
  /// always either nested or disjoint within their match, never partially
  /// overlapping. A capture with patterns of its own is scanned with those
  /// instead, like a region that ends where the capture does.
  void _emitCaptures(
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
      if (match.end > match.start) tokens.add(Token(match.start, match.end, baseScopes));
      return;
    }

    final rootScopes = [
      ...baseScopes,
      ..._scopeParts(_resolveName(captures[0]?.scopeName, match)),
    ];
    if (_scanCapture(captures[0], match.start, match.end, rootScopes)) return;

    final offsets = resolveGroupOffsets(match, groupParents);
    final spans = <({int start, int end, CompiledCapture capture})>[];
    for (final entry in captures.entries) {
      if (entry.key == 0) continue;
      final span = offsets[entry.key];
      if (span == null) continue;
      spans.add((start: span.start, end: span.end, capture: entry.value));
    }
    spans.sort((a, b) {
      if (a.start != b.start) return a.start.compareTo(b.start);
      return b.end.compareTo(a.end);
    });

    if (spans.isEmpty) {
      if (match.end > match.start) tokens.add(Token(match.start, match.end, rootScopes));
      return;
    }

    final stack = <({int end, List<String> scopes})>[
      (end: match.end, scopes: rootScopes),
    ];
    var pos = match.start;
    for (final span in spans) {
      // Inside a capture that was already scanned with its own patterns.
      if (span.start < pos) continue;
      while (stack.length > 1 && stack.last.end <= span.start) {
        final closed = stack.removeLast();
        if (pos < closed.end) tokens.add(Token(pos, closed.end, closed.scopes));
        pos = closed.end;
      }
      if (span.start > pos) {
        tokens.add(Token(pos, span.start, stack.last.scopes));
        pos = span.start;
      }
      final name = _scopeParts(_resolveName(span.capture.scopeName, match));
      // As in VS Code, what a capture's own patterns find doesn't get the
      // scopes of the captures around it.
      if (_scanCapture(
          span.capture, span.start, span.end, [...baseScopes, ...name])) {
        pos = span.end;
        continue;
      }
      stack.add((end: span.end, scopes: [...stack.last.scopes, ...name]));
    }
    while (stack.length > 1) {
      final closed = stack.removeLast();
      if (pos < closed.end) tokens.add(Token(pos, closed.end, closed.scopes));
      pos = closed.end;
    }
    if (pos < match.end) tokens.add(Token(pos, match.end, rootScopes));
  }

  /// Scans `[start, end)` with [capture]'s own patterns, if it has any.
  bool _scanCapture(
      CompiledCapture? capture, int start, int end, List<String> scopes) {
    if (capture == null ||
        start == end ||
        captureDepth >= _maxCaptureDepth ||
        capture.nested.isEmpty) {
      return false;
    }
    // Text after the capture is cut off so no pattern can match past its end;
    // text before it stays, for lookbehinds.
    _Scanner(text.substring(0, end), tokens, injections,
            captureDepth: captureDepth + 1)
        .scan(
      start: start,
      end: end,
      rootCandidates: capture.nested,
      rootScopes: scopes,
      frames: [],
    );
    return true;
  }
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

String? _resolveName(String? name, RegExpMatch match) {
  if (name == null) return null;
  return hasScopeInterpolation(name) ? resolveScopeInterpolation(name, match) : name;
}
