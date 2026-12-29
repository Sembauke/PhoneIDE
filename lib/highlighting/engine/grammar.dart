/// A TextMate grammar, parsed from its JSON form (see
/// `assets/grammars/ATTRIBUTION.md` for where that JSON comes from) into a
/// tree of [Rule]s. This file only models the grammar as written; compiling
/// it into something that can actually scan text lives in `compiler.dart`.
library;

/// One TextMate grammar: a named scope with a set of top-level [patterns]
/// and a [repository] of rules those patterns (or each other) can reference
/// with `{"include": "#name"}`.
class Grammar {
  Grammar({
    required this.scopeName,
    required this.patterns,
    required this.repository,
    this.injections = const [],
    this.name,
  });

  factory Grammar.fromJson(Map<String, Object?> json) {
    final repository = RuleRepository.fromJson(json['repository'], null);
    return Grammar(
      name: json['name'] as String?,
      scopeName: json['scopeName'] as String? ?? '',
      patterns: _patterns(json['patterns'], repository),
      repository: repository,
      injections: [
        if (json['injections'] case final Map injections)
          for (final entry in injections.entries)
            Injection.fromJson(entry.key as String,
                (entry.value as Map).cast<String, Object?>(), repository),
      ],
    );
  }

  final String? name;
  final String scopeName;
  final List<Rule> patterns;
  final RuleRepository repository;
  final List<Injection> injections;
}

/// Patterns that apply anywhere in a document, whatever region is open, except
/// inside an [excludedScopes] one, and only where nothing else matches first.
/// HTML uses one to flag a stray `<`.
class Injection {
  const Injection({required this.excludedScopes, required this.patterns});

  /// Reads the one form of selector the bundled grammars use:
  /// `R:<the grammar's own scope> - (<scope>, <parent> <scope>, ...)`.
  factory Injection.fromJson(
    String selector,
    Map<String, Object?> json,
    RuleRepository repository,
  ) {
    final excluded = _injectionSelector.firstMatch(selector)?[1];
    if (excluded == null) {
      throw FormatException('Unsupported injection selector', selector);
    }
    return Injection(
      excludedScopes: [
        for (final path in excluded.split(',')) path.trim().split(' ').last,
      ],
      patterns: _patterns(json['patterns'], repository),
    );
  }

  static final _injectionSelector = RegExp(r'^R:[\w.]+ - \(([^()]*)\)$');

  final List<String> excludedScopes;
  final List<Rule> patterns;

  bool appliesTo(List<String> scopes) => !scopes.any((scope) => excludedScopes
      .any((excluded) => scope == excluded || scope.startsWith('$excluded.')));
}

/// The named rules a `{"include": "#name"}` can refer to. A rule may declare
/// a `repository` of its own, visible only to the patterns inside it (HTML
/// does for the tags within `<svg>`, JavaScript for a template literal's
/// `${...}`); a name it doesn't define resolves in [_parent].
class RuleRepository {
  RuleRepository._(this._parent);

  factory RuleRepository.fromJson(Object? json, RuleRepository? parent) {
    final repository = RuleRepository._(parent);
    if (json is Map) {
      for (final entry in json.entries) {
        repository._rules[entry.key as String] = Rule.fromJson(
            (entry.value as Map).cast<String, Object?>(), repository);
      }
    }
    return repository;
  }

  final RuleRepository? _parent;
  final Map<String, Rule> _rules = {};

  Rule? operator [](String name) => _rules[name] ?? _parent?[name];
}

/// One rule in a grammar: something that can appear in a `patterns` array or
/// as a `repository` entry.
sealed class Rule {
  /// [enclosing] is the repository in scope where this rule is written.
  factory Rule.fromJson(Map<String, Object?> json, RuleRepository enclosing) {
    final include = json['include'];
    if (include is String) {
      return IncludeRule(target: include, repository: enclosing);
    }

    final repository = json['repository'] == null
        ? enclosing
        : RuleRepository.fromJson(json['repository'], enclosing);

    final begin = json['begin'];
    if (begin is String && (json['end'] is String)) {
      return BeginEndRule(
        scopeName: json['name'] as String?,
        contentScopeName: json['contentName'] as String?,
        beginPattern: begin,
        endPattern: json['end'] as String,
        beginCaptures: _captures(json['beginCaptures'] ?? json['captures'], repository),
        endCaptures: _captures(json['endCaptures'] ?? json['captures'], repository),
        patterns: _patterns(json['patterns'], repository),
      );
    }
    if (begin is String) {
      // A `begin`/`while` rule with no `end`. None of this project's
      // grammars use `while` (see ATTRIBUTION.md); represent it as a rule
      // that can never match rather than failing to load the grammar.
      return const GroupRule(patterns: []);
    }

    final match = json['match'];
    if (match is String) {
      return MatchRule(
        scopeName: json['name'] as String?,
        matchPattern: match,
        captures: _captures(json['captures'], repository),
      );
    }

    return GroupRule(patterns: _patterns(json['patterns'], repository));
  }

  const Rule();
}

/// `{"include": "#foo"}`, `{"include": "$self"}`, `{"include": "$base"}`, or
/// `{"include": "source.js"}` (another grammar's `scopeName`, optionally with
/// the name of one of its rules: `text.html.basic#attribute`).
class IncludeRule extends Rule {
  const IncludeRule({required this.target, required this.repository});

  final String target;

  /// Where a `#name` [target] is looked up.
  final RuleRepository repository;
}

/// `{"match": "...", "name": "...", "captures": {...}}`: a single-line match
/// with no nested scanning of its own (captures may still recurse).
class MatchRule extends Rule {
  const MatchRule({
    required this.matchPattern,
    this.scopeName,
    this.captures,
  });

  final String? scopeName;
  final String matchPattern;
  final Map<int, Capture>? captures;
}

/// `{"begin": "...", "end": "...", ...}`: a region that can span multiple
/// lines, scanning its own nested [patterns] until [endPattern] matches.
class BeginEndRule extends Rule {
  const BeginEndRule({
    required this.beginPattern,
    required this.endPattern,
    required this.patterns,
    this.scopeName,
    this.contentScopeName,
    this.beginCaptures,
    this.endCaptures,
  });

  final String? scopeName;
  final String? contentScopeName;
  final String beginPattern;
  final String endPattern;
  final Map<int, Capture>? beginCaptures;
  final Map<int, Capture>? endCaptures;
  final List<Rule> patterns;
}

/// A bare `{"patterns": [...]}` grouping rule with no scope of its own.
class GroupRule extends Rule {
  const GroupRule({required this.patterns});

  final List<Rule> patterns;
}

/// One entry of a `captures`/`beginCaptures`/`endCaptures` map: the scope to
/// apply to a capture group, and optionally nested patterns to tokenize
/// within it.
class Capture {
  const Capture({this.scopeName, this.patterns});

  final String? scopeName;
  final List<Rule>? patterns;
}

List<Rule> _patterns(Object? json, RuleRepository repository) {
  if (json is! List) return const [];
  return [
    for (final entry in json)
      Rule.fromJson((entry as Map).cast<String, Object?>(), repository),
  ];
}

Map<int, Capture>? _captures(Object? json, RuleRepository repository) {
  if (json is! Map) return null;
  final result = <int, Capture>{};
  for (final entry in json.entries) {
    final index = int.tryParse(entry.key.toString());
    if (index == null) continue;
    final value = (entry.value as Map).cast<String, Object?>();
    result[index] = Capture(
      scopeName: value['name'] as String?,
      patterns: value['patterns'] == null
          ? null
          : _patterns(value['patterns'], repository),
    );
  }
  return result;
}
