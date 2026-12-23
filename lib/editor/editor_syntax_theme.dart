import 'package:flutter/material.dart';

/// Token colors for one editor, independent of other editors and the app theme.
@immutable
class EditorSyntaxTheme {
  const EditorSyntaxTheme({
    required this.foreground,
    required this.comment,
    required this.keyword,
    required this.string,
    required this.number,
    required this.type,
    required this.function,
    required this.tag,
    required this.attribute,
    required this.operator,
    required this.punctuation,
    required this.variable,
    required this.invalid,
  });

  /// Atom One Dark, matching the editor's built-in palette. Colors are
  /// taken verbatim from the real "One Dark Pro" VS Code theme's
  /// `tokenColors` (see `scope_theme.dart`, which maps this project's
  /// TextMate scopes to these same ten colors the same way that theme
  /// does), not approximated.
  static const atomOneDark = EditorSyntaxTheme(
    foreground: Color(0xFFABB2BF),
    comment: Color(0xFF7F848E),
    keyword: Color(0xFFC678DD),
    string: Color(0xFF98C379),
    number: Color(0xFFD19A66),
    type: Color(0xFFE5C07B),
    function: Color(0xFF61AFEF),
    tag: Color(0xFFE06C75),
    attribute: Color(0xFFD19A66),
    operator: Color(0xFF56B6C2),
    punctuation: Color(0xFFABB2BF),
    variable: Color(0xFFE06C75),
    invalid: Color(0xFFFFFFFF),
  );

  /// Everforest Dark, a soft, nature-toned green palette. Each color is
  /// the real "Everforest Dark" theme's own color for the scope that most
  /// centrally defines this field (e.g. [tag] from its color for
  /// `entity.name.tag`), reusing `scope_theme.dart`'s existing scope-to-field
  /// rules rather than rederiving them, since those rules group scopes by
  /// where [atomOneDark]'s source theme happened to agree on a color, and
  /// Everforest does not always draw the same lines. Where the two
  /// disagree, a field can carry scopes Everforest itself would have
  /// colored differently (for example, [tag] also covers a few DOM/JS
  /// built-in names that Everforest leaves as plain foreground text).
  static const everforestDark = EditorSyntaxTheme(
    foreground: Color(0xFFD3C6AA),
    comment: Color(0xFF859289),
    keyword: Color(0xFFE67E80),
    string: Color(0xFFDBBC7F),
    number: Color(0xFFD699B6),
    type: Color(0xFF7FBBB3),
    function: Color(0xFFA7C080),
    tag: Color(0xFFE69875),
    attribute: Color(0xFFDBBC7F),
    operator: Color(0xFFE69875),
    punctuation: Color(0xFFD3C6AA),
    variable: Color(0xFFE69875),
    invalid: Color(0xFFDA6362),
  );

  final Color foreground;
  final Color comment;
  final Color keyword;
  final Color string;
  final Color number;
  final Color type;
  final Color function;
  final Color tag;
  final Color attribute;
  final Color operator;
  final Color punctuation;
  final Color variable;

  /// Deprecated or illegal syntax (e.g. a non-standard CSS color name, or
  /// an unrecognized HTML entity) that the real theme this is based on
  /// deliberately colors apart from every ordinary category, rather than
  /// leaving it the same as valid code.
  final Color invalid;

  EditorSyntaxTheme copyWith({
    Color? foreground,
    Color? comment,
    Color? keyword,
    Color? string,
    Color? number,
    Color? type,
    Color? function,
    Color? tag,
    Color? attribute,
    Color? operator,
    Color? punctuation,
    Color? variable,
    Color? invalid,
  }) =>
      EditorSyntaxTheme(
        foreground: foreground ?? this.foreground,
        comment: comment ?? this.comment,
        keyword: keyword ?? this.keyword,
        string: string ?? this.string,
        number: number ?? this.number,
        type: type ?? this.type,
        function: function ?? this.function,
        tag: tag ?? this.tag,
        attribute: attribute ?? this.attribute,
        operator: operator ?? this.operator,
        punctuation: punctuation ?? this.punctuation,
        variable: variable ?? this.variable,
        invalid: invalid ?? this.invalid,
      );

  @override
  bool operator ==(Object other) =>
      other is EditorSyntaxTheme &&
      foreground == other.foreground &&
      comment == other.comment &&
      keyword == other.keyword &&
      string == other.string &&
      number == other.number &&
      type == other.type &&
      function == other.function &&
      tag == other.tag &&
      attribute == other.attribute &&
      operator == other.operator &&
      punctuation == other.punctuation &&
      variable == other.variable &&
      invalid == other.invalid;

  @override
  int get hashCode => Object.hash(
        foreground,
        comment,
        keyword,
        string,
        number,
        type,
        function,
        tag,
        attribute,
        operator,
        punctuation,
        Object.hash(variable, invalid),
      );
}
