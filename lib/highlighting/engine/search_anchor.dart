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
/// models the two shapes above explicitly and resolves them against the
/// enclosing region's own anchor position; `compiled_grammar.dart`
/// classifies each pattern once, `tokenizer.dart` tracks the anchor
/// position per open region and resolves matches against it.
library;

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
}

class AnalyzedPattern {
  const AnalyzedPattern(this.anchor, this.source);

  final SearchAnchor anchor;

  /// [source] with every literal `\G` removed, since by the point
  /// [anchor] is resolved it has already been accounted for positionally;
  /// left in place it would compile as the literal letter "G".
  final String source;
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
/// Only the two shapes documented on [SearchAnchor] are resolved
/// precisely; a `\G` embedded more deeply in a larger alternation (one
/// real case among these six grammars, in a Python docstring end pattern
/// with other, non-`\G` ways to match) falls back to [SearchAnchor.none]
/// with `\G` simply removed, i.e. treated as always satisfied at whatever
/// position is being tried. That is a safe, narrow loss of precision (it
/// can only make such a branch of the pattern fire slightly more eagerly,
/// never force a position-independent zero-width match the way leaving
/// `\G` as literal "G" would), not a correctness hazard.
AnalyzedPattern analyzeSearchAnchor(String pattern) {
  if (!pattern.contains(_literalG)) {
    return AnalyzedPattern(SearchAnchor.none, pattern);
  }

  final core = pattern.replaceFirst(_freeSpacingPrefix, '').trimLeft();

  if (core.startsWith('(?!')) {
    return AnalyzedPattern(
      SearchAnchor.excludingPosition,
      pattern.replaceAll(_wrappedG, '').replaceAll(_literalG, ''),
    );
  }

  final afterLookbehinds = core.replaceFirst(_leadingLookbehinds, '');
  if (afterLookbehinds.startsWith(r'\G')) {
    return AnalyzedPattern(SearchAnchor.exactPosition, pattern.replaceAll(_literalG, ''));
  }

  return AnalyzedPattern(SearchAnchor.none, pattern.replaceAll(_literalG, ''));
}

/// A compiled pattern together with how to search it, per
/// [analyzeSearchAnchor].
class AnchoredPattern {
  const AnchoredPattern(this.regex, this.anchor);

  final RegExp? regex;
  final SearchAnchor anchor;

  /// Finds this pattern's match at or after [pos] in [line], honoring its
  /// anchor against [anchorPosition] (the enclosing frame's own `\G`, i.e.
  /// where its `begin` match ended -- see [searchAnchored]).
  RegExpMatch? search(String line, int pos, int? anchorPosition) =>
      searchAnchored(regex, anchor, line, pos, anchorPosition);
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
      final iterator = regex.allMatches(line, pos).iterator;
      return iterator.moveNext() ? iterator.current : null;
    case SearchAnchor.exactPosition:
      if (anchorPosition == null || pos != anchorPosition) return null;
      // RegExp.matchAsPrefix is declared via Pattern as `Match?`, but its
      // actual implementation returns the same RegExpMatch firstMatch and
      // allMatches do.
      return regex.matchAsPrefix(line, pos) as RegExpMatch?;
    case SearchAnchor.excludingPosition:
      final start = (anchorPosition != null && pos == anchorPosition) ? pos + 1 : pos;
      if (start > line.length) return null;
      final iterator = regex.allMatches(line, start).iterator;
      return iterator.moveNext() ? iterator.current : null;
  }
}
