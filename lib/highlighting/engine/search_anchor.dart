/// Oniguruma's `\G` anchor asserts that a position equals the offset a
/// *region's own scan* started from -- not the start of the input or of a
/// line, and not simply "wherever the tokenizer currently is": it stays
/// fixed at the position right after the enclosing `begin`/`end` region's
/// own `begin` match, for that region's whole lifetime, however many
/// tokens are matched inside it in between. These grammars rely on it
/// heavily (HTML alone uses it ~20 times, e.g. for its attribute-parsing
/// loop): `\G` by itself anchors a match to begin exactly where the
/// region was entered, rather than letting the usual forward search find
/// it further along the line (used for a rule meant to fire exactly once,
/// right as its region opens); and `(?!\G)` (the shape every `end`/`while`
/// use of `\G` in these grammars takes) means "not still sitting at the
/// position the region was entered at", i.e. "only once something else
/// has advanced past it". Treating `\G` as "the tokenizer's current
/// position" instead, re-resolved on every iteration, is a tempting
/// simplification but wrong: it makes a once-only rule like the first one
/// fire again every time the position later returns to this region's
/// patterns list with nothing else to match first, which real grammars
/// (this project's HTML included) do rely on not happening.
///
/// Dart's [RegExp] has no equivalent, and silently parses `\G` as the
/// literal letter `G`. Rather than leave that footgun in place, this
/// models the two shapes above explicitly, and any other use of `\G` (CSS's
/// `(?:\G|^)`, say) with a pair of patterns, and resolves them against the
/// enclosing region's own anchor position; `compiled_grammar.dart`
/// classifies each pattern once, `tokenizer.dart` tracks the anchor
/// position per open region and resolves matches against it.
library;

import 'package:flutter/foundation.dart';

import 'required_characters.dart';

enum SearchAnchor {
  /// No `\G`: resolved by an ordinary forward search from the current
  /// position, same as any other pattern.
  none,

  /// A bare (or lookbehind-prefixed) leading `\G`: can only match starting
  /// exactly at the current position.
  exactPosition,

  /// A `(?!\G)` (optionally followed by more pattern): can match anywhere
  /// after the current position, but never exactly at it.
  excludingPosition,

  /// Any other use of `\G`, such as one alternative of several. These need two
  /// compiled patterns: one that's right exactly at the anchor position, where
  /// `\G` holds, and one that's right everywhere else, where it doesn't.
  mixed,
}

class AnalyzedPattern {
  const AnalyzedPattern(this.anchor, this.source, {this.sourceAtAnchor});

  final SearchAnchor anchor;

  /// [source] with every literal `\G` removed, since by the point
  /// [anchor] is resolved it has already been accounted for positionally;
  /// left in place it would compile as the literal letter "G". For
  /// [SearchAnchor.mixed], what the pattern means where `\G` doesn't hold.
  final String source;

  /// For [SearchAnchor.mixed], what the pattern means where `\G` holds.
  final String? sourceAtAnchor;
}

final _freeSpacingPrefix = RegExp(r'^\(\?x\)\s*');
final _leadingLookbehinds = RegExp(r'^(?:\(\?<[=!][^)]*\))*');
final _literalG = RegExp(r'\\G');

/// A whole `(?!\G)`/`(?=\G)` lookaround wrapping nothing but `\G`: removed
/// as a unit (not just its `\G`), since what's left of a lookaround after
/// stripping only the inner `\G` would assert something quite different
/// (e.g. `(?!\G)` -> `(?!)`, a negative lookahead on an always-matching
/// empty pattern, i.e. always false -- not the "always true, enforced
/// positionally instead" that `\G`'s removal here is meant to produce).
final _wrappedG = RegExp(r'\(\?[=!]\\G\)');

/// Classifies [pattern]'s use of `\G`, if any.
///
/// A `\G` that isn't one of the two simple shapes is resolved by compiling
/// the pattern twice, with `\G` replaced by something that never matches and
/// by something that always does. That is exact as long as `\G` is tested
/// where the match starts, which holds for every use in these grammars.
AnalyzedPattern analyzeSearchAnchor(String pattern) {
  if (!pattern.contains(_literalG)) {
    return AnalyzedPattern(SearchAnchor.none, pattern);
  }

  final core = pattern.replaceFirst(_freeSpacingPrefix, '').trimLeft();

  if (!_hasTopLevelAlternation(core)) {
    if (core.startsWith(r'(?!\G)')) {
      return AnalyzedPattern(
        SearchAnchor.excludingPosition,
        pattern.replaceAll(_wrappedG, '').replaceAll(_literalG, ''),
      );
    }
    if (core.replaceFirst(_leadingLookbehinds, '').startsWith(r'\G')) {
      return AnalyzedPattern(
          SearchAnchor.exactPosition, pattern.replaceAll(_literalG, ''));
    }
  }

  return AnalyzedPattern(
    SearchAnchor.mixed,
    pattern.replaceAll(_literalG, '(?!)'),
    sourceAtAnchor: pattern.replaceAll(_literalG, '(?:)'),
  );
}

/// Whether [pattern] has a `|` outside every group and character class, so
/// that its first alternative doesn't speak for the whole of it.
bool _hasTopLevelAlternation(String pattern) {
  var depth = 0;
  var inClass = false;
  for (var i = 0; i < pattern.length; i++) {
    final char = pattern[i];
    if (char == '\\') {
      i++;
    } else if (inClass) {
      if (char == ']') inClass = false;
    } else if (char == '[') {
      inClass = true;
    } else if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
    } else if (char == '|' && depth == 0) {
      return true;
    }
  }
  return false;
}

/// A compiled pattern together with how to search it, per
/// [analyzeSearchAnchor].
class AnchoredPattern {
  AnchoredPattern(this.regex, this.anchor,
      {this.regexAtAnchor, this.startsAtFinalArrow = false});

  final RegExp? regex;

  /// For [SearchAnchor.mixed]; see [AnalyzedPattern.sourceAtAnchor].
  final RegExp? regexAtAnchor;
  final SearchAnchor anchor;

  /// Whether [regex] came without its [notBeforeFinalArrow], so that it may
  /// not match before the `=>` that ends the line, if there is one.
  final bool startsAtFinalArrow;

  /// What a line needs to have for [regex] to match there.
  late final CharacterSet required =
      regex == null ? CharacterSet.empty : requiredCharacters(regex!);
}

/// How the TypeScript grammars say that a `=` isn't followed by an arrow at the
/// end of the line. As a part of the pattern, it reads the rest of the line for
/// every `=`, which takes seconds on a line of 100 KB. The answer is the same
/// for all of them, so `tokenizer.dart` looks for that arrow once instead.
const notBeforeFinalArrow = r'(?!\s*.*=>\s*$)';

/// Debug builds only: how many characters forward searches have covered, so
/// tests can check that the total grows in step with a line's length.
@visibleForTesting
int debugSearchedCharacters = 0;

RegExpMatch? _searchForward(RegExp regex, String line, int start) {
  final iterator = regex.allMatches(line, start).iterator;
  final match = iterator.moveNext() ? iterator.current : null;
  assert(() {
    debugSearchedCharacters += (match?.start ?? line.length) - start;
    return true;
  }());
  return match;
}

/// Finds [regex]'s match at or after [pos] in [line], honoring [anchor]
/// against [anchorPosition]: the position `\G` itself resolves to, i.e.
/// where the enclosing `begin`/`end` region's own `begin` match ended (or
/// null if there is no enclosing region, or it was entered on an earlier
/// line -- `\G` is only ever meant to fire during the same single-line
/// scan that entered it, never a later one). Null if [regex] is null
/// (failed to compile) or no match satisfies it.
RegExpMatch? searchAnchored(
  RegExp? regex,
  SearchAnchor anchor,
  String line,
  int pos,
  int? anchorPosition,
) {
  if (regex == null) return null;
  switch (anchor) {
    case SearchAnchor.none:
      return _searchForward(regex, line, pos);
    case SearchAnchor.exactPosition:
      if (anchorPosition == null || pos != anchorPosition) return null;
      // RegExp.matchAsPrefix is declared via Pattern as `Match?`, but its
      // actual implementation returns the same RegExpMatch firstMatch and
      // allMatches do.
      return regex.matchAsPrefix(line, pos) as RegExpMatch?;
    // The anchor position itself is [AnchoredPattern.regexAtAnchor]'s to match.
    case SearchAnchor.mixed:
    case SearchAnchor.excludingPosition:
      final start = (anchorPosition != null && pos == anchorPosition)
          ? codePointBoundary(line, pos + 1)
          : pos;
      if (start > line.length) return null;
      return _searchForward(regex, line, start);
  }
}

/// [offset], or the position after it if it falls between the two halves of
/// a surrogate pair (an emoji, say) in [text].
int codePointBoundary(String text, int offset) {
  if (offset <= 0 || offset >= text.length) return offset;
  final splitsPair = (text.codeUnitAt(offset) & 0xFC00) == 0xDC00 &&
      (text.codeUnitAt(offset - 1) & 0xFC00) == 0xD800;
  return splitsPair ? offset + 1 : offset;
}
