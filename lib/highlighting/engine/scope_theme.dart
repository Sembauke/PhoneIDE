/// Resolves a token's TextMate scopes (as `tokenizer.dart` emits them, e.g.
/// `support.type.property-name.css`) to one of [EditorSyntaxTheme]'s fields.
/// This mapping from a scope to a field (e.g. "this is a [EditorSyntaxTheme.tag]")
/// is the same for every [EditorSyntaxTheme]; only the color each field
/// holds changes between one and another (see [EditorSyntaxTheme.atomOneDark]
/// vs [EditorSyntaxTheme.everforestDark]).
///
/// Every rule below, and [EditorSyntaxTheme.atomOneDark]'s color values,
/// were derived mechanically from the real "One Dark Pro" VS Code theme's
/// own `tokenColors` (see `assets/grammars/ATTRIBUTION.md`): a one-off
/// script resolved, for every distinct scope string any of this project's
/// six bundled grammars can produce, which of that theme's real rules wins
/// under real TextMate scope-selector matching (deepest scope in the stack,
/// then the most specific/longest-selector rule, then whichever of equal
/// specificity was defined last) -- then kept only the rules that actually
/// won for at least one of those scopes, in that same priority order. That
/// is why some results are surprising (e.g. a CSS unit suffix like the `%`
/// in `80%` is colored like a tag, not like the number beside it; a
/// built-in function like Python's `len` is colored differently from a
/// user-defined one): they are not guesses, they are what that theme
/// actually renders.
///
/// [colorForScopes] checks the innermost (last) scope first, falling back
/// outward, mirroring that same "deepest scope wins" rule; within one
/// scope's own candidates, the ordering below (most specific selector
/// first) mirrors "most specific selector wins".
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
/// grammar itself doesn't bother naming them. This is this project's own
/// addition, not part of the derived theme rules above.
Color colorForToken(String text, List<String> scopes, EditorSyntaxTheme theme) {
  final color = colorForScopes(scopes, theme);
  if (color == theme.foreground && _bracketCharacters.contains(text)) {
    return theme.punctuation;
  }
  return color;
}

typedef _Rule = (bool Function(String scope), Color Function(EditorSyntaxTheme));

Color? _colorForScope(String scope, EditorSyntaxTheme theme) {
  for (final (matches, color) in _rules) {
    if (matches(scope)) return color(theme);
  }
  return null;
}

/// A TextMate scope selector matches a scope that equals it exactly, or
/// that extends it with further dot-separated segments (e.g. selector
/// `keyword.operator` matches scope `keyword.operator` itself and
/// `keyword.operator.arithmetic.css`, but not `keyword.operatorish`).
bool _matches(String scope, String selector) =>
    scope == selector || scope.startsWith('$selector.');

/// Ordered most specific first (more dot-segments in the matched prefix
/// before less), exactly as derived; each comment names the originating
/// theme rule's index in `tokenColors` and its real color, for traceability
/// back to `tool/derive_theme_mapping.py`'s output.
final List<_Rule> _rules = [
  (($s) => _matches($s, 'variable.parameter.function.language.special.cls.python'), (t) => t.type), // [7] #e5c07b
  (($s) => _matches($s, 'variable.parameter.function.language.special.self.python'), (t) => t.type), // [6] #e5c07b
  (($s) => _matches($s, 'invalid.deprecated.entity.other.attribute-name.html'), (t) => t.attribute), // [147] #d19a66
  (($s) => _matches($s, 'constant.character.format.placeholder.other.python'), (t) => t.number), // [70] #d19a66
  (($s) => _matches($s, 'entity.other.attribute-name.class.css'), (t) => t.attribute), // [111] #d19a66
  (($s) => _matches($s, 'keyword.operator.assignment.compound.js'), (t) => t.operator), // [73] #56b6c2
  (($s) => _matches($s, 'keyword.operator.assignment.compound.ts'), (t) => t.operator), // [73] #56b6c2
  (($s) => _matches($s, 'punctuation.definition.arguments.begin.python'), (t) => t.foreground), // [68] #abb2bf
  (($s) => _matches($s, 'punctuation.definition.arguments.end.python'), (t) => t.foreground), // [68] #abb2bf
  (($s) => _matches($s, 'punctuation.definition.list.begin.python'), (t) => t.foreground), // [68] #abb2bf
  (($s) => _matches($s, 'punctuation.definition.list.end.python'), (t) => t.foreground), // [68] #abb2bf
  (($s) => _matches($s, 'variable.parameter.function.language.python'), (t) => t.number), // [64] #d19a66
  (($s) => _matches($s, 'support.constant.color.w3c-standard-color-name.css'), (t) => t.number), // [43] #d19a66
  (($s) => _matches($s, 'variable.other.constant.property'), (t) => t.tag), // [255] #e06c75
  (($s) => _matches($s, 'entity.other.attribute-name.pseudo-class'), (t) => t.operator), // [211] #56b6c2
  (($s) => _matches($s, 'entity.other.attribute-name.pseudo-element'), (t) => t.operator), // [211] #56b6c2
  (($s) => _matches($s, 'variable.parameter.function.js'), (t) => t.tag), // [198] #e06c75
  (($s) => _matches($s, 'punctuation.definition.template-expression.begin'), (t) => t.keyword), // [192] #c678dd
  (($s) => _matches($s, 'punctuation.definition.template-expression.end'), (t) => t.keyword), // [192] #c678dd
  (($s) => _matches($s, 'support.type.builtin.ts'), (t) => t.type), // [184] #e5c07b
  (($s) => _matches($s, 'support.type.builtin.tsx'), (t) => t.type), // [184] #e5c07b
  (($s) => _matches($s, 'support.type.primitive.ts'), (t) => t.type), // [184] #e5c07b
  (($s) => _matches($s, 'support.type.primitive.tsx'), (t) => t.type), // [184] #e5c07b
  (($s) => _matches($s, 'meta.function.decorator.python'), (t) => t.function), // [173] #61afef
  (($s) => _matches($s, 'invalid.illegal.unrecognized-tag.html'), (t) => t.tag), // [144] #e06c75
  (($s) => _matches($s, 'punctuation.section.embedded.begin'), (t) => t.keyword), // [141] #c678dd
  (($s) => _matches($s, 'punctuation.section.embedded.end'), (t) => t.keyword), // [141] #c678dd
  (($s) => _matches($s, 'entity.other.attribute-name.id'), (t) => t.function), // [110] #61afef
  (($s) => _matches($s, 'keyword.operator.expression.delete'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'keyword.operator.expression.in'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'keyword.operator.expression.instanceof'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'keyword.operator.expression.of'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'keyword.operator.expression.typeof'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'keyword.operator.expression.void'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'entity.name.type.class'), (t) => t.type), // [85] #e5c07b
  (($s) => _matches($s, 'keyword.operator.assignment.compound'), (t) => t.keyword), // [72] #c678dd
  (($s) => _matches($s, 'meta.function-call.generic.python'), (t) => t.function), // [69] #61afef
  (($s) => _matches($s, 'punctuation.separator.arguments.python'), (t) => t.foreground), // [68] #abb2bf
  (($s) => _matches($s, 'keyword.operator.logical.python'), (t) => t.keyword), // [66] #c678dd
  (($s) => _matches($s, 'support.variable.property.dom'), (t) => t.tag), // [57] #e06c75
  (($s) => _matches($s, 'support.variable.property.process'), (t) => t.number), // [51] #d19a66
  (($s) => _matches($s, 'keyword.operator.expression.keyof'), (t) => t.keyword), // [49] #c678dd
  (($s) => _matches($s, 'support.variable.object.node'), (t) => t.tag), // [47] #e06c75
  (($s) => _matches($s, 'support.variable.object.process'), (t) => t.tag), // [47] #e06c75
  (($s) => _matches($s, 'entity.name.type.module'), (t) => t.type), // [46] #e5c07b
  (($s) => _matches($s, 'support.type.object.module'), (t) => t.type), // [45] #e5c07b
  (($s) => _matches($s, 'support.constant.property-value.css'), (t) => t.number), // [39] #d19a66
  (($s) => _matches($s, 'support.constant.property.math'), (t) => t.number), // [27] #d19a66
  (($s) => _matches($s, 'keyword.operator.expression.import'), (t) => t.function), // [25] #61afef
  (($s) => _matches($s, 'keyword.operator.quantifier.regexp'), (t) => t.number), // [15] #d19a66
  (($s) => _matches($s, 'constant.other.character-class.regexp'), (t) => t.tag), // [13] #e06c75
  (($s) => _matches($s, 'punctuation.parenthesis.begin.python'), (t) => t.foreground), // [5] #abb2bf
  (($s) => _matches($s, 'punctuation.parenthesis.end.python'), (t) => t.foreground), // [5] #abb2bf
  (($s) => _matches($s, 'punctuation.separator.element.python'), (t) => t.foreground), // [5] #abb2bf
  (($s) => _matches($s, 'punctuation.separator.period.python'), (t) => t.foreground), // [5] #abb2bf
  (($s) => _matches($s, 'support.variable.magic.python'), (t) => t.tag), // [4] #e06c75
  (($s) => _matches($s, 'constant.character.escape'), (t) => t.operator), // [261] #56b6c2
  (($s) => _matches($s, 'entity.other.inherited-class'), (t) => t.type), // [256] #e5c07b
  (($s) => _matches($s, 'variable.other.object'), (t) => t.type), // [254] #e5c07b
  (($s) => _matches($s, 'punctuation.definition.comment'), (t) => t.comment), // [243] #7f848e
  (($s) => _matches($s, 'meta.brace.square'), (t) => t.foreground), // [242] #abb2bf
  (($s) => _matches($s, 'constant.character.entity'), (t) => t.tag), // [210] #e06c75
  (($s) => _matches($s, 'keyword.operator.assignment'), (t) => t.operator), // [203] #56b6c2
  (($s) => _matches($s, 'meta.template.expression'), (t) => t.foreground), // [193] #abb2bf
  (($s) => _matches($s, 'keyword.other.unit'), (t) => t.tag), // [115] #e06c75
  (($s) => _matches($s, 'entity.other.attribute-name'), (t) => t.attribute), // [109] #d19a66
  (($s) => _matches($s, 'entity.name.tag'), (t) => t.tag), // [108] #e06c75
  (($s) => _matches($s, 'punctuation.definition.constant'), (t) => t.number), // [107] #d19a66
  (($s) => _matches($s, 'support.constant.font-name'), (t) => t.number), // [101] #d19a66
  (($s) => _matches($s, 'support.type.property-name'), (t) => t.foreground), // [98] #abb2bf
  (($s) => _matches($s, 'keyword.operator.new'), (t) => t.keyword), // [95] #c678dd
  (($s) => _matches($s, 'entity.name.type'), (t) => t.type), // [89] #e5c07b
  (($s) => _matches($s, 'entity.name.function'), (t) => t.function), // [83] #61afef
  (($s) => _matches($s, 'support.type.python'), (t) => t.operator), // [65] #56b6c2
  (($s) => _matches($s, 'keyword.operator.arithmetic'), (t) => t.operator), // [58] #56b6c2
  (($s) => _matches($s, 'keyword.operator.comparison'), (t) => t.operator), // [58] #56b6c2
  (($s) => _matches($s, 'keyword.operator.decrement'), (t) => t.operator), // [58] #56b6c2
  (($s) => _matches($s, 'keyword.operator.increment'), (t) => t.operator), // [58] #56b6c2
  (($s) => _matches($s, 'keyword.operator.relational'), (t) => t.operator), // [58] #56b6c2
  (($s) => _matches($s, 'support.variable.dom'), (t) => t.tag), // [57] #e06c75
  (($s) => _matches($s, 'support.function.console'), (t) => t.function), // [52] #61afef
  (($s) => _matches($s, 'keyword.operator.optional'), (t) => t.keyword), // [49] #c678dd
  (($s) => _matches($s, 'keyword.operator.ternary'), (t) => t.keyword), // [49] #c678dd
  (($s) => _matches($s, 'support.constant.json'), (t) => t.number), // [48] #d19a66
  (($s) => _matches($s, 'meta.object-literal.key'), (t) => t.tag), // [47] #e06c75
  (($s) => _matches($s, 'support.variable.property'), (t) => t.tag), // [47] #e06c75
  (($s) => _matches($s, 'variable.other.readwrite'), (t) => t.tag), // [47] #e06c75
  (($s) => _matches($s, 'keyword.operator.bitwise'), (t) => t.operator), // [37] #56b6c2
  (($s) => _matches($s, 'keyword.operator.logical'), (t) => t.operator), // [36] #56b6c2
  (($s) => _matches($s, 'variable.other.constant'), (t) => t.type), // [28] #e5c07b
  (($s) => _matches($s, 'support.constant.math'), (t) => t.type), // [26] #e5c07b
  (($s) => _matches($s, 'punctuation.separator.key-value'), (t) => t.foreground), // [24] #abb2bf
  (($s) => _matches($s, 'string.regexp'), (t) => t.tag), // [262] #e06c75
  // A real rule, not just a fallback: the real theme deliberately colors
  // deprecated/illegal syntax apart from every ordinary category.
  (($s) => _matches($s, 'invalid.deprecated'), (t) => t.invalid), // [146] #ffffff
  (($s) => _matches($s, 'invalid.illegal'), (t) => t.invalid), // [142] #ffffff
  (($s) => _matches($s, 'meta.selector'), (t) => t.keyword), // [112] #c678dd
  (($s) => _matches($s, 'constant.numeric'), (t) => t.number), // [105] #d19a66
  (($s) => _matches($s, 'meta.tag'), (t) => t.foreground), // [102] #abb2bf
  // Built-in/library functions (`support.function.*`, e.g. Python's `len`)
  // read differently in the real theme from user-defined ones
  // (`entity.name.function.*`, mapped to `function` below): this reuses
  // `operator`'s color only because the two happen to coincide in it, not
  // because a built-in call is conceptually an operator.
  (($s) => _matches($s, 'support.function'), (t) => t.operator), // [97] #56b6c2
  (($s) => _matches($s, 'keyword.control'), (t) => t.keyword), // [90] #c678dd
  (($s) => _matches($s, 'support.class'), (t) => t.type), // [85] #e5c07b
  (($s) => _matches($s, 'variable.language'), (t) => t.type), // [78] #e5c07b
  (($s) => _matches($s, 'keyword.operator'), (t) => t.foreground), // [71] #abb2bf
  (($s) => _matches($s, 'meta.embedded'), (t) => t.foreground), // [0] #abb2bf
  (($s) => _matches($s, 'comment'), (t) => t.comment), // [243] #7f848e
  (($s) => _matches($s, 'constant'), (t) => t.number), // [106] #d19a66
  (($s) => _matches($s, 'string'), (t) => t.string), // [103] #98c379
  (($s) => _matches($s, 'storage'), (t) => t.keyword), // [93] #c678dd
  (($s) => _matches($s, 'variable'), (t) => t.tag), // [76] #e06c75
  (($s) => _matches($s, 'keyword'), (t) => t.keyword), // [74] #c678dd
];
