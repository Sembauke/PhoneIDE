/// The upstream `textmate/javascript.tmbundle` grammar (unlike this
/// project's TypeScript/TSX grammar, which has dedicated `function-call`
/// rules) only scopes a function's *declaration* -- `function foo() {}` --
/// never a call like `console.log(x)`. Real editors (and this one, before
/// this file existed) widely patch this in with two small heuristic rules;
/// this does the same, appended to the grammar's own top-level patterns so
/// they're only tried after everything the real grammar already recognizes.
library;

/// Appends generic function-call heuristics to [grammar]'s top-level
/// `patterns`, mutating and returning the same map. [grammar] must already
/// be decoded JSON (a `Map<String, Object?>` with a `patterns` list, or
/// none yet).
Map<String, Object?> patchJavaScriptFunctionCalls(Map<String, Object?> grammar) {
  final patterns = ((grammar['patterns'] as List?) ?? const <Object?>[]).toList();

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
