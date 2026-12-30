/// Turns a parsed [Grammar] into something that can actually scan text: its
/// `include`s resolved (including across grammars, e.g. HTML's embedded
/// `source.css`/`source.js`), its regexes compiled, and its pattern lists
/// flattened once so tokenizing never has to walk the grammar's own
/// structure again. One [CompiledGrammar] is built per language at startup
/// and reused for the app's whole lifetime; `tokenizer.dart` only reads it.
library;

import 'backreferences.dart';
import 'capture_offsets.dart';
import 'free_spacing.dart';
import 'grammar.dart';
import 'search_anchor.dart';

/// Looks up a [CompiledGrammar] by its TextMate `scopeName` (e.g.
/// `source.css`), for `{"include": "source.css"}` style cross-grammar
/// includes such as HTML embedding CSS and JavaScript.
abstract class GrammarRepository {
  CompiledGrammar? byScopeName(String scopeName);
}

typedef GrammarLogger = void Function(String message);

/// A leaf a tokenizer can actually try to match at a scan position: either a
/// single-line [CompiledMatch] or the opening of a [CompiledBeginEnd]
/// region.
sealed class CompiledLeaf {
  const CompiledLeaf();
}

class CompiledMatch extends CompiledLeaf {
  const CompiledMatch({
    required this.rule,
    required this.pattern,
    required this.captures,
    required this.groupParents,
  });

  final MatchRule rule;
  final AnchoredPattern pattern;
  final Map<int, CompiledCapture>? captures;

  /// This match's own capture-group nesting (see `capture_offsets.dart`),
  /// needed to place each capture within the match since Dart's [RegExp]
  /// doesn't expose per-group offsets itself.
  final Map<int, int> groupParents;
}

class CompiledBeginEnd extends CompiledLeaf {
  CompiledBeginEnd({
    required this.rule,
    required this.beginPattern,
    required this.staticEndPattern,
    required this.endAnchor,
    required this.endPatternSource,
    required this.endPatternSourceAtAnchor,
    required this.endCaseSensitive,
    required this.endUnicode,
    required this.beginCaptures,
    required this.endCaptures,
    required this.beginGroupParents,
    required this.endGroupParents,
    required List<CompiledLeaf> Function() nested,
  }) : _nestedThunk = nested;

  final BeginEndRule rule;
  final AnchoredPattern beginPattern;

  /// The compiled `end` pattern, if it has no `\N` backreference to a
  /// `begin` capture group (the common case) and compiled successfully.
  /// Null means the tokenizer must resolve it per-occurrence from
  /// [endPatternSource] and that occurrence's `begin` match instead, via
  /// [resolveBackreferencedPattern]; [endAnchor] applies either way.
  final AnchoredPattern? staticEndPattern;
  final SearchAnchor endAnchor;

  /// [BeginEndRule.endPattern] with its `(?i)`/`(?x)` flags and `\G`
  /// already resolved away (see `free_spacing.dart`/`search_anchor.dart`),
  /// ready for `\N` backreference substitution.
  final String endPatternSource;

  /// The same for where `\G` holds, if [endAnchor] is [SearchAnchor.mixed].
  final String? endPatternSourceAtAnchor;

  /// Whether [endPatternSource] (and any per-occurrence pattern resolved
  /// from it) should compile case-sensitively.
  final bool endCaseSensitive;

  /// Whether it should compile in Unicode mode; see `free_spacing.dart`.
  final bool endUnicode;

  final Map<int, CompiledCapture>? beginCaptures;
  final Map<int, CompiledCapture>? endCaptures;

  /// Capture-group nesting for [BeginEndRule.beginPattern] /
  /// [BeginEndRule.endPattern] respectively; see [CompiledMatch.groupParents].
  /// Substituting a backreference's literal (regex-escaped) text into the
  /// end pattern never changes its paren structure, so this stays valid
  /// whether or not [staticEndPattern] applies.
  final Map<int, int> beginGroupParents;
  final Map<int, int> endGroupParents;

  final List<CompiledLeaf> Function() _nestedThunk;
  List<CompiledLeaf>? _nested;

  /// This region's own nested patterns, flattened. Computed lazily so a
  /// grammar with deep nesting only pays for the branches real input
  /// actually reaches.
  List<CompiledLeaf> get nested => _nested ??= _nestedThunk();
}

class _FlagsAndAnchor {
  const _FlagsAndAnchor(this.source, this.sourceAtAnchor, this.anchor,
      this.caseSensitive, this.unicode, this.startsAtFinalArrow);
  final String source;
  final String? sourceAtAnchor;
  final SearchAnchor anchor;
  final bool caseSensitive;
  final bool unicode;

  /// See [AnchoredPattern.startsAtFinalArrow].
  final bool startsAtFinalArrow;
}

class CompiledCapture {
  CompiledCapture({required this.scopeName, required List<CompiledLeaf> Function()? nested})
      : _nestedThunk = nested;

  final String? scopeName;

  final List<CompiledLeaf> Function()? _nestedThunk;
  List<CompiledLeaf>? _nested;

  List<CompiledLeaf> get nested => _nested ??= (_nestedThunk?.call() ?? const []);
}

class CompiledGrammar {
  CompiledGrammar._({
    required this.scopeName,
    required Grammar grammar,
    required GrammarRepository repository,
    required GrammarLogger? logger,
  })  : _grammar = grammar,
        _repository = repository,
        _logger = logger;

  /// Compiles [grammar]. [repository] resolves any `include`s that name
  /// another grammar's `scopeName`; it may still be filling in as other
  /// grammars compile, since lookups happen lazily on first use.
  factory CompiledGrammar.compile(
    Grammar grammar,
    GrammarRepository repository, {
    GrammarLogger? logger,
  }) {
    return CompiledGrammar._(
      scopeName: grammar.scopeName,
      grammar: grammar,
      repository: repository,
      logger: logger,
    );
  }

  final String scopeName;
  final Grammar _grammar;
  final GrammarRepository _repository;
  final GrammarLogger? _logger;

  /// Flattened pattern lists, by the identity of the [Rule], [Capture] or
  /// pattern list each came from.
  final Map<Object, List<CompiledLeaf>> _flattened = Map.identity();
  final Set<String> _loggedFailures = {};

  /// This grammar's top-level patterns, flattened and compiled. Lazy so a
  /// grammar that's only ever reached through a cross-grammar include (and
  /// never used standalone) doesn't pay to compile twice.
  late final List<CompiledLeaf> topLevel = _flatten(_grammar.patterns, _grammar);

  /// This grammar's own injections. They apply to a whole document in this
  /// grammar, but not where another grammar includes it.
  late final List<(Injection, List<CompiledLeaf>)> injections = [
    for (final injection in _grammar.injections)
      (injection, _flatten(injection.patterns, injection)),
  ];

  RegExp? _compile(String pattern, _FlagsAndAnchor analyzed) {
    try {
      return RegExp(
        pattern,
        caseSensitive: analyzed.caseSensitive,
        unicode: analyzed.unicode,
      );
    } catch (error) {
      _logFailureOnce(
        'pattern:$pattern',
        'phone_ide: grammar "$scopeName" could not compile pattern, '
            'skipping it: ${_truncate(pattern)} ($error)',
      );
      return null;
    }
  }

  AnchoredPattern _compileAnchored(_FlagsAndAnchor analyzed) {
    final sourceAtAnchor = analyzed.sourceAtAnchor;
    return AnchoredPattern(
      _compile(analyzed.source, analyzed),
      analyzed.anchor,
      startsAtFinalArrow: analyzed.startsAtFinalArrow,
      regexAtAnchor:
          sourceAtAnchor == null ? null : _compile(sourceAtAnchor, analyzed),
    );
  }

  /// Resolves a raw TextMate pattern's `(?i)`/`(?x)` flags (see
  /// `free_spacing.dart`) before classifying its `\G` usage (see
  /// `search_anchor.dart`): free-spacing mode's insignificant whitespace
  /// would otherwise break the compact-substring matching `\G` analysis
  /// relies on, e.g. turning `(?!\G)` into `(?! \G )`.
  _FlagsAndAnchor _analyzeFlagsAndAnchor(String pattern) {
    final startsAtFinalArrow = pattern.endsWith(notBeforeFinalArrow);
    if (startsAtFinalArrow) {
      pattern =
          pattern.substring(0, pattern.length - notBeforeFinalArrow.length);
    }
    final normalized = normalizePattern(pattern);
    final anchorAnalyzed = analyzeSearchAnchor(normalized.source);
    return _FlagsAndAnchor(
      anchorAnalyzed.source,
      anchorAnalyzed.sourceAtAnchor,
      anchorAnalyzed.anchor,
      normalized.caseSensitive,
      normalized.unicode,
      startsAtFinalArrow,
    );
  }

  void _logFailureOnce(String key, String message) {
    if (_loggedFailures.add(key)) _logger?.call(message);
  }

  String _truncate(String text) => text.length > 60 ? text.substring(0, 60) : text;

  List<CompiledLeaf> _flatten(
    List<Rule> patterns,
    Object source, {
    Set<Object>? visiting,
  }) {
    final cached = _flattened[source];
    if (cached != null) return cached;

    final active = visiting ?? Set<Object>.identity();
    if (!active.add(source)) {
      // A rule recursively includes the list currently being built. Real
      // self-nesting constructs (a CSS rule-set inside a rule-set, a JS
      // template literal inside a template literal) go through a
      // begin/end region first, which breaks this static recursion with a
      // dynamic stack frame instead; a cycle reached here would mean the
      // same pattern list includes itself with no such region in between,
      // which none of this project's grammars do. Stop rather than loop.
      return const [];
    }

    final result = <CompiledLeaf>[];
    for (final rule in patterns) {
      result.addAll(_compileRule(rule, active));
    }
    active.remove(source);
    _flattened[source] = result;
    return result;
  }

  List<CompiledLeaf> _compileRule(Rule rule, Set<Object> visiting) {
    switch (rule) {
      // Capture groups are always counted in the analyzed source, the one
      // that's actually compiled: a raw free-spacing pattern's comments can
      // contain parentheses of their own (`# (ECMAScript 6)`), which would
      // otherwise be counted as groups the compiled regex doesn't have.
      case MatchRule():
        final analyzed = _analyzeFlagsAndAnchor(rule.matchPattern);
        return [
          CompiledMatch(
            rule: rule,
            pattern: _compileAnchored(analyzed),
            captures: _compileCaptures(rule.captures),
            groupParents: computeGroupParents(analyzed.source),
          ),
        ];
      case BeginEndRule():
        final beginAnalyzed = _analyzeFlagsAndAnchor(rule.beginPattern);
        final endAnalyzed = _analyzeFlagsAndAnchor(rule.endPattern);
        final needsDynamicEnd = hasBackreference(endAnalyzed.source);
        return [
          CompiledBeginEnd(
            rule: rule,
            beginPattern: _compileAnchored(beginAnalyzed),
            staticEndPattern: needsDynamicEnd ? null : _compileAnchored(endAnalyzed),
            endAnchor: endAnalyzed.anchor,
            endPatternSource: endAnalyzed.source,
            endPatternSourceAtAnchor: endAnalyzed.sourceAtAnchor,
            endCaseSensitive: endAnalyzed.caseSensitive,
            endUnicode: endAnalyzed.unicode,
            beginCaptures: _compileCaptures(rule.beginCaptures),
            endCaptures: _compileCaptures(rule.endCaptures),
            beginGroupParents: computeGroupParents(beginAnalyzed.source),
            endGroupParents: computeGroupParents(endAnalyzed.source),
            nested: () => _flatten(rule.patterns, rule),
          ),
        ];
      case GroupRule():
        return _flatten(rule.patterns, rule, visiting: visiting);
      case IncludeRule():
        return _compileInclude(rule, visiting);
    }
  }

  Map<int, CompiledCapture>? _compileCaptures(Map<int, Capture>? captures) {
    if (captures == null) return null;
    return {
      for (final entry in captures.entries)
        entry.key: CompiledCapture(
          scopeName: entry.value.scopeName,
          nested: entry.value.patterns == null
              ? null
              : () => _flatten(entry.value.patterns!, entry.value),
        ),
    };
  }

  List<CompiledLeaf> _compileInclude(IncludeRule rule, Set<Object> visiting) {
    final target = rule.target;
    if (target == r'$self' || target == r'$base') {
      return _flatten(_grammar.patterns, _grammar, visiting: visiting);
    }
    if (target.startsWith('#')) {
      final name = target.substring(1);
      final referenced = rule.repository[name];
      if (referenced == null) {
        _logFailureOnce(
          'include:$name',
          'phone_ide: grammar "$scopeName" has no repository entry '
              '"$name" for {"include": "$target"}, skipping it.',
        );
        return const [];
      }
      return _compileRule(referenced, visiting);
    }
    if (target == scopeName) {
      return _flatten(_grammar.patterns, _grammar, visiting: visiting);
    }
    final hash = target.indexOf('#');
    final other = _repository
        .byScopeName(hash == -1 ? target : target.substring(0, hash));
    if (other == null) {
      _logFailureOnce(
        'include:$target',
        'phone_ide: grammar "$scopeName" includes unknown scope '
            '"$target", skipping it.',
      );
      return const [];
    }
    if (hash == -1) return other.topLevel;
    final name = target.substring(hash + 1);
    return other._compileInclude(
      IncludeRule(target: '#$name', repository: other._grammar.repository),
      Set.identity(),
    );
  }
}
