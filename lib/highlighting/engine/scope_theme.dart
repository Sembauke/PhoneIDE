/// Resolves a token's TextMate scopes (as `tokenizer.dart` emits them, e.g.
/// `support.type.property-name.css`) to one of [EditorSyntaxTheme]'s dozen
/// colors. [EditorSyntaxTheme] is a small, fixed palette (not a full
/// scope-selector theme like a real `.tmTheme`), so this maps common scope
/// *roots* to the closest field rather than matching arbitrary selectors.
///
/// [colorForScopes] checks the innermost (last) scope first, falling back
/// outward: the most specific rule that actually matched a token is the one
/// that should color it, e.g. a CSS property name's `support.type` root
/// shouldn't be out-voted by its enclosing `meta.property-list.css`.
library;

import 'package:flutter/material.dart';

import '../../editor/editor_syntax_theme.dart';

Color colorForScopes(List<String> scopes, EditorSyntaxTheme theme) {
  for (var i = scopes.length - 1; i >= 0; i--) {
    final color = _colorForScope(scopes[i], theme);
    if (color != null) return color;
  }
  return theme.foreground;
}

const _bracketCharacters = {'(', ')', '[', ']', '{', '}'};

/// [colorForScopes], with one addition: a bracket that no scope claimed
/// (several of this project's grammars leave generic `(`/`{`/`[` as bare,
/// unnamed group delimiters -- see e.g. `javascript.json`'s own
/// `function-call` rule) still reads as punctuation rather than falling
/// all the way back to plain text, matching how most editors treat
/// brackets as meaningful structure worth distinguishing even when the
/// grammar itself doesn't bother naming them.
Color colorForToken(String text, List<String> scopes, EditorSyntaxTheme theme) {
  final color = colorForScopes(scopes, theme);
  if (color == theme.foreground && _bracketCharacters.contains(text)) {
    return theme.punctuation;
  }
  return color;
}

typedef _Rule = (bool Function(String scope), Color Function(EditorSyntaxTheme));

Color? _colorForScope(String scope, EditorSyntaxTheme theme) {
  // Marks a defining character inside some other entity (e.g. the leading
  // `.`/`#` CSS gives its own captures group ahead of a class/id selector's
  // name). Unlike a string's or comment's own delimiter, it has no color of
  // its own: treat it as absent so the scope below it (the entity it
  // decorates) gets to answer instead.
  if (_starts(scope, 'punctuation.definition.entity.')) return null;
  for (final (matches, color) in _rules) {
    if (matches(scope)) return color(theme);
  }
  return null;
}

bool _starts(String scope, String prefix) => scope.startsWith(prefix);
bool _ends(String scope, String suffix) => scope.endsWith(suffix);

/// Ordered most specific first: a scope is checked against each of these in
/// turn, so e.g. `storage.type.` is claimed before the more general
/// `storage.` catches everything else storage-ish as a keyword.
final List<_Rule> _rules = [
  (($s) => _starts($s, 'comment.'), (t) => t.comment),
  // A comment's own delimiter (`//`, `/*`) reads as part of the comment,
  // not as generic punctuation -- unlike a string's or tag's quotes/angle
  // brackets, which this project's theme keeps as punctuation.
  (($s) => _starts($s, 'punctuation.definition.comment.'), (t) => t.comment),
  (($s) => _starts($s, 'string.'), (t) => t.string),
  (($s) => _starts($s, 'constant.numeric.'), (t) => t.number),
  (($s) => _starts($s, 'constant.language.'), (t) => t.number),
  (($s) => _starts($s, 'constant.other.color'), (t) => t.number),
  // A CSS selector's element name (`body`, `*`) shares HTML's tag-name
  // scope root but reads better alongside its class/id selector siblings
  // (both "type"-like) than as an HTML tag's.
  (($s) => _starts($s, 'entity.name.tag.') && _ends($s, '.css'), (t) => t.type),
  (($s) => _starts($s, 'entity.name.tag.'), (t) => t.tag),
  // CSS class/id selectors share HTML's generic attribute-name scope root
  // but read better as a "type"-like color than as an attribute's.
  (($s) => _starts($s, 'entity.other.attribute-name.class.'), (t) => t.type),
  (($s) => _starts($s, 'entity.other.attribute-name.id.'), (t) => t.type),
  (($s) => _starts($s, 'entity.other.attribute-name.'), (t) => t.attribute),
  (($s) => _starts($s, 'support.type.property-name.'), (t) => t.attribute),
  (($s) => _starts($s, 'entity.name.function.'), (t) => t.function),
  (($s) => _starts($s, 'support.function.'), (t) => t.function),
  (($s) => _starts($s, 'entity.name.type.'), (t) => t.type),
  (($s) => _starts($s, 'entity.name.class.'), (t) => t.type),
  (($s) => _starts($s, 'support.class.'), (t) => t.type),
  (($s) => _starts($s, 'support.type.'), (t) => t.type),
  (($s) => _starts($s, 'storage.type.'), (t) => t.type),
  (($s) => _starts($s, 'keyword.operator.'), (t) => t.operator),
  // A unit suffix (the `%` in `80%`, or `px`/`em`/...) is part of a numeric
  // value, not a language keyword, even though CSS's grammar roots its
  // scope at `keyword.`.
  (($s) => _starts($s, 'keyword.other.unit.'), (t) => t.number),
  (($s) => _starts($s, 'keyword.'), (t) => t.keyword),
  (($s) => _starts($s, 'storage.'), (t) => t.keyword),
  (($s) => _starts($s, 'variable.'), (t) => t.variable),
  (($s) => _starts($s, 'punctuation.'), (t) => t.punctuation),
  // A CSS color keyword (`red`, `transparent`) is a literal value, like a
  // string, rather than the kind of symbolic constant the generic
  // `support.constant.` rule below is meant for.
  (($s) => _starts($s, 'support.constant.color.'), (t) => t.string),
  // CSS's grammar scopes its "extended" named colors (e.g. `burlywood`) as
  // `invalid.deprecated.color.*` rather than `support.constant.color.*` --
  // a historical CSS2.1-vs-extended-color-list distinction in the upstream
  // grammar, not an actual error -- but it's still a color literal like its
  // "standard" sibling above.
  (($s) => _starts($s, 'invalid.deprecated.color.'), (t) => t.string),
  (($s) => _starts($s, 'support.constant.'), (t) => t.number),
];
