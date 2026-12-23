import 'package:flutter/material.dart';
import 'package:phone_ide/editor/editor_syntax_theme.dart';
import 'package:phone_ide/highlighting/engine/incremental_highlighter.dart';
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

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // A new highlighter per distinct language keeps this region's own
    // incremental cache from being thrown away by, or itself confusing, a
    // highlighter for some other language the controller used earlier.
    if (_highlighterLanguage != _language) {
      _highlighter = TextMateHighlighterRegistry.instance.highlighterFor(_language);
      _highlighterLanguage = _language;
    }
    final highlighted = _highlighter?.buildTextSpan(
          text,
          style: style,
          syntaxTheme: syntaxTheme,
        ) ??
        TextSpan(style: style, text: text);
    if (!withComposing ||
        !value.isComposingRangeValid ||
        value.composing.isCollapsed) {
      return highlighted;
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
    return TextSpan(children: spans);
  }
}
