/// Small corrections to the upstream `textmate/javascript.tmbundle` grammar,
/// applied when it loads so the bundled JSON stays unchanged from upstream:
///
/// - Calls. Unlike this project's TypeScript/TSX grammar, it only gives a
///   function's *declaration* -- `function foo() {}` -- a function scope. A
///   direct call like `foo(x)` gets a `meta.` scope no theme colors, and a
///   method like `console.log(x)` none at all. Real editors widely patch
///   this in, as this does.
/// - Class fields and unfinished code. It scopes `class`, `function`,
///   `static` and `extends` as invalid wherever they don't fit its own
///   ES2015 rules, which flags a valid `static count = 0` and flashes an
///   error at everyone halfway through typing `function foo`.
library;

/// Applies this file's corrections to [grammar], appending the method-call
/// ones to its top-level `patterns` so they're only tried after everything
/// it already recognizes. Mutates and returns the same map. [grammar] must already
/// be decoded JSON (a `Map<String, Object?>` with a `patterns` list, or
/// none yet).
Map<String, Object?> patchJavaScriptFunctionCalls(
    Map<String, Object?> grammar) {
  final patterns =
      ((grammar['patterns'] as List?) ?? const <Object?>[]).toList();

  for (final rule in patterns) {
    if (rule is Map && rule['match'] == _keywordsOutOfPlace) {
      rule['name'] = 'storage.type.js';
    }
  }
  _renameCallee(grammar['repository']);

  patterns.addAll(const [
    // `foo(`: a bare identifier immediately followed by a call's `(`.
    {
      'name': 'entity.name.function.js',
      'match': r'\b([A-Za-z_$][A-Za-z0-9_$]*)\s*(?=\()',
    },
    // `.foo`: a property/method access after a dot, whether or not it
    // turns out to be called -- the rule above already wins any tie where
    // it also is, since it's tried first.
    {
      'match': r'(\.)\s*([A-Za-z_$][A-Za-z0-9_$]*)\b',
      'captures': {
        '2': {'name': 'support.function.js'},
      },
    },
  ]);

  grammar['patterns'] = patterns;
  return grammar;
}

const _keywordsOutOfPlace =
    r'(?<!\.|\$)\b(class|function|static|extends)\b(?!\$)';

/// Gives the name in a direct call the same scope a declaration has.
void _renameCallee(Object? repository) {
  if (repository is! Map) return;
  final calls = repository['function-call'];
  if (calls is! Map) return;
  for (final rule in (calls['patterns'] as List?) ?? const <Object?>[]) {
    final callee = ((rule as Map)['beginCaptures'] as Map?)?['1'];
    if (callee is Map) callee['name'] = 'entity.name.function.js';
  }
}
