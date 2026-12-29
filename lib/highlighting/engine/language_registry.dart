/// Loads this package's bundled TextMate grammars (`assets/grammars/*.json`,
/// from the upstream sources listed in `assets/grammars/ATTRIBUTION.md`) and compiles them once into
/// [CompiledGrammar]s, resolving cross-grammar includes like HTML's
/// embedded `source.css`/`source.js` against each other. Adding a new
/// language means adding its JSON here and one line to [_grammarAssets]/
/// [_languageAliases] -- nothing else in the engine needs to change.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'compiled_grammar.dart';
import 'grammar.dart';

typedef LanguageRegistryLogger = void Function(String message);

/// Maps each canonical language id to the grammar asset that renders it.
/// `jsx` intentionally has no asset of its own and shares `tsx`'s: TSX is a
/// strict syntactic superset of JSX (see ATTRIBUTION.md), and there is no
/// standalone JSX grammar in the same upstream family as the TypeScript one
/// this project otherwise uses.
const Map<String, String> _grammarAssets = {
  'html': 'assets/grammars/html_derivative.json',
  'css': 'assets/grammars/css.json',
  'javascript': 'assets/grammars/javascript.json',
  'python': 'assets/grammars/python.json',
  'typescript': 'assets/grammars/typescript.json',
  'tsx': 'assets/grammars/tsx.json',
  'jsx': 'assets/grammars/tsx.json',
};

/// Grammars that are only used by the ones above: `html_derivative.json` is a
/// few rules on top of `html.json`.
const List<String> _includedGrammarAssets = ['assets/grammars/html.json'];

const Map<String, String> _languageAliases = {
  'html': 'html',
  'htm': 'html',
  'css': 'css',
  'javascript': 'javascript',
  'js': 'javascript',
  'python': 'python',
  'py': 'python',
  'typescript': 'typescript',
  'ts': 'typescript',
  'tsx': 'tsx',
  'jsx': 'jsx',
};

class LanguageRegistry implements GrammarRepository {
  LanguageRegistry({AssetBundle? assetBundle, LanguageRegistryLogger? logger})
      : _assetBundle = assetBundle ?? rootBundle,
        _logger = logger ?? debugPrint;

  static const Set<String> supportedLanguages = {
    'html',
    'css',
    'javascript',
    'python',
    'typescript',
    'tsx',
    'jsx',
  };

  final AssetBundle _assetBundle;
  final LanguageRegistryLogger _logger;
  final Map<String, CompiledGrammar> _byLanguage = {};
  final Map<String, CompiledGrammar> _byScopeName = {};

  bool _isInitialized = false;
  Future<void>? _initializeFuture;

  bool get isInitialized => _isInitialized;

  static String? canonicalizeLanguage(String language) {
    final normalized = language.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    return _languageAliases[normalized];
  }

  /// Loads and compiles every grammar in [_grammarAssets]. Safe to call more
  /// than once; later calls await the same, single load.
  Future<void> initialize() => _initializeFuture ??= _initializeInternal();

  Future<void> _initializeInternal() async {
    try {
      // jsx and tsx share one asset: load and compile each distinct path once.
      final compiledByPath = <String, Future<CompiledGrammar>>{};

      for (final entry in _grammarAssets.entries) {
        final compiled = compiledByPath.putIfAbsent(
          entry.value,
          () => _loadAndCompile(entry.value),
        );
        _byLanguage[entry.key] = await compiled;
      }

      final included = [
        for (final path in _includedGrammarAssets) await _loadAndCompile(path),
      ];
      for (final compiled in [..._byLanguage.values, ...included]) {
        _byScopeName[compiled.scopeName] = compiled;
      }

      _isInitialized = true;
    } catch (error) {
      // Leaves _isInitialized false, so every language permanently falls
      // back to plain text rather than leaving the app's caller (which
      // doesn't expect this Future to fail) with an unhandled error.
      _logger(
        'phone_ide: TextMate initialization failed, falling back to plain '
        'text. Error: $error',
      );
    }
  }

  Future<CompiledGrammar> _loadAndCompile(String assetPath) async {
    final json = jsonDecode(await _loadAssetString(assetPath)) as Map<String, Object?>;
    final grammar = Grammar.fromJson(json);
    return CompiledGrammar.compile(grammar, this, logger: _logger);
  }

  /// Flutter keys this package's own assets by their plain declared path
  /// (e.g. `assets/grammars/html.json`) only when this package is the
  /// Flutter project's root -- true for this package's own tests and
  /// example app. A host app that merely depends on this package (like a
  /// real consumer) instead keys them under `packages/phone_ide/...`. Try
  /// the plain path first and fall back to the prefixed one so both work.
  Future<String> _loadAssetString(String assetPath) async {
    try {
      return await _assetBundle.loadString(assetPath);
    } catch (_) {
      return _assetBundle.loadString('packages/phone_ide/$assetPath');
    }
  }

  /// The compiled grammar to use for [language] (already canonicalized by
  /// [canonicalizeLanguage]), or null if it isn't one of
  /// [supportedLanguages] or [initialize] hasn't completed.
  CompiledGrammar? grammarForLanguage(String language) => _byLanguage[language];

  @override
  CompiledGrammar? byScopeName(String scopeName) => _byScopeName[scopeName];
}
