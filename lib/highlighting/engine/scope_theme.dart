/// Resolves a token's TextMate scopes (as `tokenizer.dart` emits them, e.g.
/// `support.type.property-name.css`) to one of [EditorSyntaxTheme]'s fields.
/// This mapping from a scope to a field (e.g. "this is a [EditorSyntaxTheme.tag]")
/// is the same for every [EditorSyntaxTheme]; only the color each field
/// holds changes between one preset and another, or a custom one built with
/// [EditorSyntaxTheme.copyWith].
///
/// The mapping is the one VS Code's default "Dark Modern" theme makes (see
/// `assets/grammars/ATTRIBUTION.md`), so that what shares a color there shares
/// a field here. In Python, [colorForPythonName] adds what the grammar can't
/// know, like VS Code's Python extension does there.
///
/// [colorForScopes] checks the innermost (last) scope first, falling back
/// outward, and within one scope the most specific selector wins, as in
/// VS Code.
library;

import 'package:flutter/material.dart';

import '../../editor/editor_syntax_theme.dart';
import 'python_names.dart';

Color colorForScopes(List<String> scopes, EditorSyntaxTheme theme) {
  for (var i = scopes.length - 1; i >= 0; i--) {
    final color = _colorForScope(scopes[i], theme);
    if (color != null) return color;
  }
  return theme.foreground;
}

const _bracketCharacters = {'(', ')', '[', ']', '{', '}'};

/// [colorForScopes], with one addition: a bracket that is otherwise plain
/// text gets the punctuation color, so that a theme can set brackets apart.
/// This is this project's own addition, not part of the rules below.
Color colorForToken(String text, List<String> scopes, EditorSyntaxTheme theme) {
  final color = colorForScopes(scopes, theme);
  if (color == theme.foreground && _bracketCharacters.contains(text)) {
    return theme.punctuation;
  }
  return color;
}

/// The color for a name in Python code, or null to keep the one its [scopes]
/// give it.
Color? colorForPythonName(
    PythonNameKind kind, List<String> scopes, EditorSyntaxTheme theme) {
  // `self` and `cls` are parameters, but the grammar sets them apart.
  if (scopes.isNotEmpty &&
      scopes.last.startsWith('variable.language.special')) {
    return null;
  }
  return switch (kind) {
    PythonNameKind.unknown => null,
    PythonNameKind.function => theme.function,
    PythonNameKind.type || PythonNameKind.module => theme.type,
    PythonNameKind.variable || PythonNameKind.argument => theme.variable,
    PythonNameKind.constant => theme.constant,
  };
}

/// A TextMate scope selector matches a scope that equals it exactly, or
/// that extends it with further dot-separated segments (e.g. selector
/// `keyword.operator` matches scope `keyword.operator` itself and
/// `keyword.operator.arithmetic.css`, but not `keyword.operatorish`), so the
/// most specific selector is found by dropping one segment at a time.
Color? _colorForScope(String scope, EditorSyntaxTheme theme) {
  var end = scope.length;
  while (end > 0) {
    final field = _fields[scope.substring(0, end)];
    if (field != null) return field(theme);
    end = scope.lastIndexOf('.', end - 1);
  }
  return null;
}

/// Every selector in VS Code's `dark_modern.json` (and the `dark_plus.json`
/// and `dark_vs.json` it includes) that a scope in one of the bundled grammars
/// can match, grouped by its color there.
final Map<String, Color Function(EditorSyntaxTheme)> _fields = {
  // #d4d4d4
  'entity.name.label': (t) => t.foreground, // #c8c8c8
  'meta.embedded': (t) => t.foreground,
  'meta.template.expression': (t) => t.foreground,
  'variable.legacy.builtin.python': (t) => t.foreground,
  'keyword.operator': (t) => t.operator,

  // #808080
  'punctuation.definition.tag': (t) => t.tagPunctuation,

  // #6a9955
  'comment': (t) => t.comment,

  // #569cd6
  'constant.character': (t) => t.keyword,
  'constant.language': (t) => t.keyword,
  'keyword': (t) => t.keyword,
  'keyword.operator.expression': (t) => t.keyword,
  'keyword.operator.logical.python': (t) => t.keyword,
  'keyword.operator.new': (t) => t.keyword,
  'punctuation.definition.template-expression.begin': (t) => t.keyword,
  'punctuation.definition.template-expression.end': (t) => t.keyword,
  'punctuation.section.embedded': (t) => t.keyword,
  'storage': (t) => t.keyword,
  'variable.language': (t) => t.keyword,
  'entity.name.tag': (t) => t.tag,

  // #c586c0
  'keyword.control': (t) => t.controlKeyword,

  // #9cdcfe
  'entity.other.attribute-name': (t) => t.attribute,
  'meta.object-literal.key': (t) => t.variable,
  'support.variable': (t) => t.variable,
  'variable': (t) => t.variable,
  'support.type.property-name': (t) => t.property,
  'support.type.vendored.property-name': (t) => t.property,
  'variable.argument.css': (t) => t.property,
  'variable.css': (t) => t.property,

  // #4fc1ff
  'variable.other.constant': (t) => t.constant,
  'variable.other.enummember': (t) => t.constant,

  // #b5cea8
  'constant.numeric': (t) => t.number,
  'keyword.other.unit': (t) => t.number,

  // #ce9178
  'constant.other.color.rgb-value': (t) => t.string,
  'keyword.operator.negation.regexp': (t) => t.string,
  'punctuation.character.set.begin.regexp': (t) => t.string,
  'punctuation.character.set.end.regexp': (t) => t.string,
  'punctuation.definition.character-class.regexp': (t) => t.string,
  'punctuation.definition.group.assertion.regexp': (t) => t.string,
  'punctuation.definition.group.regexp': (t) => t.string,
  'string': (t) => t.string,
  'support.constant.color': (t) => t.string,
  'support.constant.font-name': (t) => t.string,
  'support.constant.media': (t) => t.string,
  'support.constant.property-value': (t) => t.string,
  'support.other.parenthesis.regexp': (t) => t.string,

  // #d16969
  'constant.character.set.regexp': (t) => t.regexp,
  'constant.other.character-class.regexp': (t) => t.regexp,
  'constant.other.character-class.set.regexp': (t) => t.regexp,
  'string.regexp': (t) => t.regexp,

  // #dcdcaa
  'entity.name.function': (t) => t.function,
  'keyword.control.anchor.regexp': (t) => t.function,
  'keyword.operator.or.regexp': (t) => t.function,
  'support.function': (t) => t.function,

  // #4ec9b0
  'entity.name.type': (t) => t.type,
  'entity.other.inherited-class': (t) => t.type,
  'support.class': (t) => t.type,
  'support.constant.dom': (t) => t.type,
  'support.constant.json': (t) => t.type,
  'support.constant.math': (t) => t.type,
  'support.type': (t) => t.type,

  // #d7ba7d
  'entity.name.tag.css': (t) => t.selector,
  'entity.other.attribute-name.class': (t) => t.selector,
  'entity.other.attribute-name.id': (t) => t.selector,
  'entity.other.attribute-name.pseudo-class': (t) => t.selector,
  'entity.other.attribute-name.pseudo-element': (t) => t.selector,
  'constant.character.escape': (t) => t.escape,
  'keyword.operator.quantifier.regexp': (t) => t.escape,

  // #f44747
  'invalid': (t) => t.invalid,
};
