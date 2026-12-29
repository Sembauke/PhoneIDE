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
    Color? property,
    Color? selector,
    Color? controlKeyword,
    Color? constant,
    Color? regexp,
    Color? escape,
    Color? tagPunctuation,
  })  : property = property ?? variable,
        selector = selector ?? tag,
        controlKeyword = controlKeyword ?? keyword,
        constant = constant ?? type,
        regexp = regexp ?? string,
        escape = escape ?? operator,
        tagPunctuation = tagPunctuation ?? punctuation;

  /// Everforest Dark, a soft, nature-toned green palette, and this editor's
  /// default theme. Each color is the real "Everforest Dark" theme's own
  /// color for the scope that most centrally defines this field (e.g. [tag]
  /// from its color for `entity.name.tag`). Which scopes share a field follows
  /// VS Code's default theme (see `scope_theme.dart`), and Everforest does not
  /// always draw the same lines, so a field can carry scopes Everforest itself
  /// would have colored differently.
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
    property: Color(0xFF83C092),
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

  /// Deprecated or illegal syntax (e.g. an unclosed CSS string, or
  /// an unrecognized HTML entity) that the real theme this is based on
  /// deliberately colors apart from every ordinary category, rather than
  /// leaving it the same as valid code.
  final Color invalid;

  /// CSS property names (`color`, `margin`, and custom ones like `--main`).
  /// The same as [variable] unless given.
  final Color property;

  /// CSS selectors (`h2`, `.card`, `#title`, `:hover`). The same as [tag]
  /// unless given.
  final Color selector;

  /// Keywords that steer the program, such as `if`, `return` and `import`, and
  /// CSS at-rules such as `@media`. The same as [keyword] unless given.
  final Color controlKeyword;

  /// Names declared with `const` in JavaScript and TypeScript, and enum
  /// members. The same as [type] unless given.
  final Color constant;

  /// Regular expressions. The same as [string] unless given.
  final Color regexp;

  /// Escapes in strings, such as `\n`, and in CSS. The same as [operator]
  /// unless given.
  final Color escape;

  /// The `<`, `/` and `>` around HTML and JSX tags. The same as [punctuation]
  /// unless given.
  final Color tagPunctuation;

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
    Color? property,
    Color? selector,
    Color? controlKeyword,
    Color? constant,
    Color? regexp,
    Color? escape,
    Color? tagPunctuation,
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
        property: property ?? this.property,
        selector: selector ?? this.selector,
        controlKeyword: controlKeyword ?? this.controlKeyword,
        constant: constant ?? this.constant,
        regexp: regexp ?? this.regexp,
        escape: escape ?? this.escape,
        tagPunctuation: tagPunctuation ?? this.tagPunctuation,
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
      invalid == other.invalid &&
      property == other.property &&
      selector == other.selector &&
      controlKeyword == other.controlKeyword &&
      constant == other.constant &&
      regexp == other.regexp &&
      escape == other.escape &&
      tagPunctuation == other.tagPunctuation;

  @override
  int get hashCode => Object.hashAll([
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
        variable,
        invalid,
        property,
        selector,
        controlKeyword,
        constant,
        regexp,
        escape,
        tagPunctuation,
      ]);
}
