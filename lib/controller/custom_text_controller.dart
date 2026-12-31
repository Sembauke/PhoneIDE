import 'package:flutter/material.dart';
import 'package:phone_ide/editor/editor_syntax_theme.dart';
import 'package:phone_ide/highlighting/engine/incremental_highlighter.dart';
import 'package:phone_ide/highlighting/engine/tokenizer.dart';
import 'package:phone_ide/highlighting/textmate_highlighter_registry.dart';

class TextEditingControllerIDE extends TextEditingController {
  TextEditingControllerIDE({
    Key? key,
    this.font,
    String language = 'HTML',
    EditorSyntaxTheme? syntaxTheme,
  })  : _language = language,
        _syntaxTheme = syntaxTheme;

  String _language;
  int? indentTabWidth;

  /// The lines above and below this text, if it is part of a longer document.
  /// Only used to highlight this text as a part of it. Takes effect the next
  /// time the text is built.
  String? textBefore;
  String? textAfter;
  final TextStyle? font;
  EditorSyntaxTheme? _syntaxTheme;
  IncrementalHighlighter? _highlighter;
  String? _highlighterLanguage;

  String get language => _language;

  set language(String value) {
    if (_language == value) return;
    _language = value;
    notifyListeners();
  }

  EditorSyntaxTheme? get syntaxTheme => _syntaxTheme;

  set syntaxTheme(EditorSyntaxTheme? value) {
    if (_syntaxTheme == value) return;
    _syntaxTheme = value;
    notifyListeners();
  }

  /// What the highlighter finds in the whole document, and the line of it that
  /// this text starts at. Null until this text has been highlighted once.
  ({List<String> lines, List<List<Token>> tokens, int firstLine})? tokenize() {
    if (_highlighterLanguage != _language) return null;
    _highlighter
      ?..textBefore = textBefore
      ..textAfter = textAfter;
    return _highlighter?.tokenize(text);
  }

  int? _hiddenFrom;

  /// Leaves out the rest of the line after [offset], without moving anything,
  /// for when it is drawn somewhere else.
  void hideRestOfLine(int? offset, {bool notify = true}) {
    if (_hiddenFrom == offset) return;
    _hiddenFrom = offset;
    if (notify) notifyListeners();
  }

  /// The code after [offset] on its line, in color.
  List<TextSpan> restOfLine(int offset) {
    final row = '\n'.allMatches(text.substring(0, offset)).length;
    final lines = _highlighter
        ?.buildTextSpan(text, syntaxTheme: syntaxTheme)
        .children;
    if (lines == null) return const [];
    return _splitLine(lines[row * 2] as TextSpan, _columnOf(offset)).$2;
  }

  int _columnOf(int offset) =>
      offset == 0 ? 0 : offset - (text.lastIndexOf('\n', offset - 1) + 1);

  static (List<TextSpan>, List<TextSpan>) _splitLine(
      TextSpan line, int column) {
    final before = <TextSpan>[], after = <TextSpan>[];
    var at = 0;
    for (final span in line.children?.cast<TextSpan>() ?? [line]) {
      final text = span.text ?? '';
      final cut = (column - at).clamp(0, text.length);
      if (cut > 0) {
        before.add(TextSpan(text: text.substring(0, cut), style: span.style));
      }
      if (cut < text.length) {
        after.add(TextSpan(text: text.substring(cut), style: span.style));
      }
      at += text.length;
    }
    return (before, after);
  }

  void _hideRestOfLine(TextSpan highlighted) {
    final offset = _hiddenFrom;
    if (offset == null || offset >= text.length || text[offset] == '\n') return;
    final row = '\n'.allMatches(text.substring(0, offset)).length;
    final lines = highlighted.children!;
    final (before, after) =
        _splitLine(lines[row * 2] as TextSpan, _columnOf(offset));
    lines[row * 2] = TextSpan(children: [
      ...before,
      for (final span in after)
        TextSpan(
            text: span.text, style: const TextStyle(color: Colors.transparent)),
    ]);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // A new highlighter per distinct language keeps this region's own
    // incremental cache from being thrown away by, or itself confusing, a
    // highlighter for some other language the controller used earlier.
    // There is none until the grammars have loaded, so keep asking until then.
    final registry = TextMateHighlighterRegistry.instance;
    if (_highlighter == null || _highlighterLanguage != _language) {
      _highlighter = registry.highlighterFor(_language);
      _highlighterLanguage = _language;
    }
    _highlighter
      ?..textBefore = textBefore
      ..textAfter = textAfter;
    final highlighted = _highlighter?.buildTextSpan(
          text,
          style: style,
          syntaxTheme: syntaxTheme,
        ) ??
        registry.buildTextSpan(
          text: text,
          language: _language,
          style: style,
          syntaxTheme: syntaxTheme,
        );
    if (_highlighter != null) _hideRestOfLine(highlighted);
    if (!withComposing ||
        !value.isComposingRangeValid ||
        value.composing.isCollapsed) {
      return _expandIndentTabs(highlighted, context, style);
    }

    var offset = 0;
    final spans = <InlineSpan>[];
    final composing = value.composing;
    void visit(TextSpan span, TextStyle inherited) {
      final resolvedStyle = inherited.merge(span.style);
      final text = span.text;
      if (text != null && text.isNotEmpty) {
        final end = offset + text.length;
        final startInText = (composing.start - offset).clamp(0, text.length);
        final endInText = (composing.end - offset).clamp(0, text.length);
        if (startInText < endInText) {
          if (startInText > 0) {
            spans.add(TextSpan(
                text: text.substring(0, startInText), style: resolvedStyle));
          }
          spans.add(TextSpan(
            text: text.substring(startInText, endInText),
            style: resolvedStyle.copyWith(
              decoration: TextDecoration.combine([
                if (resolvedStyle.decoration != null) resolvedStyle.decoration!,
                TextDecoration.underline,
              ]),
            ),
          ));
          if (endInText < text.length) {
            spans.add(TextSpan(
                text: text.substring(endInText), style: resolvedStyle));
          }
        } else {
          spans.add(TextSpan(text: text, style: resolvedStyle));
        }
        offset = end;
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        if (child is TextSpan) visit(child, resolvedStyle);
      }
    }

    visit(highlighted, const TextStyle());
    return _expandIndentTabs(TextSpan(children: spans), context, style);
  }

  TextSpan _expandIndentTabs(
      TextSpan source, BuildContext context, TextStyle? style) {
    final width = indentTabWidth;
    if (width == null || !text.contains('\t')) return source;
    final painter = TextPainter(
        text: TextSpan(text: ' ', style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context))
      ..layout();
    final spaceWidth = painter.width;
    painter.dispose();
    var leading = true;
    var column = 0;
    final result = <InlineSpan>[];
    void visit(TextSpan span, TextStyle inherited) {
      final resolved = inherited.merge(span.style);
      final value = span.text ?? '';
      var start = 0;
      for (var i = 0; i < value.length; i++) {
        final char = value.codeUnitAt(i);
        if (char == 9 && leading) {
          if (i > start) {
            result.add(
                TextSpan(text: value.substring(start, i), style: resolved));
          }
          final spaces = width - column % width;
          result.add(WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: SizedBox(width: spaceWidth * spaces, height: 1)));
          column += spaces;
          start = i + 1;
        } else if (char == 10 || char == 13) {
          leading = true;
          column = 0;
        } else if (leading && char == 32) {
          column++;
        } else if (char != 12 && char != 0xfeff) {
          leading = false;
        }
      }
      if (start < value.length) {
        result.add(TextSpan(text: value.substring(start), style: resolved));
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        if (child is TextSpan) visit(child, resolved);
      }
    }

    visit(source, style ?? const TextStyle());
    return TextSpan(children: result);
  }
}
