/// A thin façade over `highlighting/engine/`: the real TextMate grammar
/// compiler, line tokenizer and incremental cache. It owns the one shared
/// [LanguageRegistry] (so grammars load once for the whole app) and offers
/// two ways to use it: [buildTextSpan], a stateless one-shot call kept for
/// compatibility, and [highlighterFor], which hands out a fresh
/// [IncrementalHighlighter] sharing the loaded grammars --
/// `custom_text_controller.dart` keeps one of those per controller so
/// edits only re-tokenize the lines that changed.
library;

import 'package:flutter/material.dart';

import 'engine/incremental_highlighter.dart';
import 'engine/language_registry.dart';
import '../editor/editor_syntax_theme.dart';

typedef HighlighterLogger = void Function(String message);

class TextMateHighlighterRegistry {
  TextMateHighlighterRegistry._({AssetBundle? assetBundle, HighlighterLogger? logger})
      : _logger = logger ?? debugPrint,
        _registry = LanguageRegistry(assetBundle: assetBundle, logger: logger);

  static final TextMateHighlighterRegistry instance = TextMateHighlighterRegistry._();

  @visibleForTesting
  static TextMateHighlighterRegistry createForTests({
    AssetBundle? assetBundle,
    HighlighterLogger? logger,
  }) {
    return TextMateHighlighterRegistry._(assetBundle: assetBundle, logger: logger);
  }

  static Set<String> get supportedLanguages => LanguageRegistry.supportedLanguages;

  static String? canonicalizeLanguage(String language) =>
      LanguageRegistry.canonicalizeLanguage(language);

  HighlighterLogger _logger;
  LanguageRegistry _registry;
  final Set<String> _loggedUnsupportedLanguages = {};

  bool get isInitialized => _registry.isInitialized;

  Future<void> initialize() => _registry.initialize();

  /// Highlights [text] as [language] from scratch (no incremental reuse --
  /// this call carries no state of its own between calls). For an
  /// editable document that changes line by line, get a highlighter once
  /// via [highlighterFor] and keep calling it, as `TextEditingControllerIDE`
  /// does, so edits only re-tokenize the lines that actually changed.
  TextSpan buildTextSpan({
    required String text,
    required String language,
    TextStyle? style,
    EditorSyntaxTheme? syntaxTheme,
  }) {
    final highlighter = highlighterFor(language);
    if (highlighter == null) {
      // A theme's foreground still applies to a plain-text fallback, so
      // switching themes doesn't leave stale colors on unsupported-language
      // or not-yet-initialized text.
      final fallbackStyle = syntaxTheme == null
          ? style
          : (style ?? const TextStyle()).copyWith(color: syntaxTheme.foreground);
      return TextSpan(style: fallbackStyle, text: text);
    }
    return highlighter.buildTextSpan(text, style: style, syntaxTheme: syntaxTheme);
  }

  /// A fresh [IncrementalHighlighter] for [language], sharing this
  /// registry's already-loaded grammars, or null if [language] isn't
  /// supported or grammars haven't finished loading yet.
  IncrementalHighlighter? highlighterFor(String language) {
    final canonical = canonicalizeLanguage(language);
    if (canonical == null) {
      _logUnsupportedLanguage(language);
      return null;
    }
    if (!_registry.isInitialized) return null;

    final grammar = _registry.grammarForLanguage(canonical);
    if (grammar == null) return null;
    return IncrementalHighlighter(grammar,
        isTypeScript: canonical == 'typescript' || canonical == 'tsx');
  }

  void _logUnsupportedLanguage(String language) {
    final key = language.trim().toLowerCase();
    if (!_loggedUnsupportedLanguages.add(key)) return;
    _logger(
      'phone_ide: Unsupported language "$language". '
      'Supported languages: ${supportedLanguages.join(', ')}.',
    );
  }

  @visibleForTesting
  void configureForTests({AssetBundle? assetBundle, HighlighterLogger? logger}) {
    _logger = logger ?? debugPrint;
    _registry = LanguageRegistry(assetBundle: assetBundle, logger: logger);
    _loggedUnsupportedLanguages.clear();
  }
}
