/// Helpers for the two places TextMate grammars interpolate a `begin`
/// match's capture groups into another string: a backreference (`\1`-`\9`)
/// inside an `end` pattern (so e.g. an HTML closing tag matches the same
/// name its opening tag captured), and `$1`-`$9` inside a `name` or
/// `contentName` (so one rule can produce a different scope per occurrence,
/// e.g. `meta.element.structure.$2.html`).
library;

final _backreference = RegExp(r'\\([1-9])');
final _scopeInterpolation =
    RegExp(r'[$\\]([1-9])|\$\{([1-9]):/(downcase|upcase)\}');

bool hasBackreference(String pattern) => _backreference.hasMatch(pattern);

/// Substitutes each `\N` in [pattern] with the literal, regex-escaped text
/// [groups] captured for group N (or nothing, if that group didn't
/// participate in the match). The result is itself a valid regex source
/// string (every substituted character is escaped), suitable for both
/// compiling and for [Frame] state-equality comparisons.
String substituteBackreferences(String pattern, Match groups) {
  return pattern.replaceAllMapped(_backreference, (match) {
    final index = int.parse(match.group(1)!);
    if (index > groups.groupCount) return '';
    final text = groups.group(index);
    return text == null ? '' : RegExp.escape(text);
  });
}

/// [substituteBackreferences] followed by compiling the result. Returns
/// null if it still isn't a valid Dart [RegExp].
RegExp? resolveBackreferencedPattern(
  String pattern,
  Match groups, {
  bool caseSensitive = true,
  bool unicode = false,
}) {
  try {
    return RegExp(
      substituteBackreferences(pattern, groups),
      caseSensitive: caseSensitive,
      unicode: unicode,
    );
  } catch (_) {
    return null;
  }
}

bool hasScopeInterpolation(String? scopeName) =>
    scopeName != null && _scopeInterpolation.hasMatch(scopeName);

/// Substitutes each `$N`/`\N` in [scopeName] with the literal text [groups]
/// captured for group N, for grammars whose rule produces a different scope
/// name per occurrence (e.g. one tag-matching rule naming its scope after
/// the specific tag it matched). `${N:/downcase}` and `${N:/upcase}` do the
/// same with the text's case changed, as CSS does for units: both `10px` and
/// `10PX` are `keyword.other.unit.px.css`.
String resolveScopeInterpolation(String scopeName, Match groups) {
  return scopeName.replaceAllMapped(_scopeInterpolation, (match) {
    final index = int.parse((match.group(1) ?? match.group(2))!);
    if (index > groups.groupCount) return '';
    final text = groups.group(index) ?? '';
    return switch (match.group(3)) {
      'downcase' => text.toLowerCase(),
      'upcase' => text.toUpperCase(),
      _ => text,
    };
  });
}
