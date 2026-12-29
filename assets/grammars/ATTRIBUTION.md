# Grammar attribution

The syntax highlighting engine in `lib/highlighting/` tokenizes code using the
TextMate grammars below, converted from their original Apple property-list
XML (`.plist` / `.tmLanguage`) form into plain JSON by
`tool/grammars/convert_plist_to_json.py`. The conversion only changes the
container format (XML plist nodes to equivalent JSON values, in the same
order); the grammar rules and their scope names are unchanged from upstream.
See `tool/grammars/sources.json` for the exact source URLs and retrieval
dates.

| File | Language(s) | Upstream source | License |
| --- | --- | --- | --- |
| `html.json` | HTML | [textmate/html.tmbundle](https://github.com/textmate/html.tmbundle) | Permissive license embedded in the repository's README; no dedicated `LICENSE` file |
| `css.json` | CSS | [textmate/css.tmbundle](https://github.com/textmate/css.tmbundle) | Permissive license embedded in the repository's README; no dedicated `LICENSE` file |
| `javascript.json` | JavaScript | [textmate/javascript.tmbundle](https://github.com/textmate/javascript.tmbundle) | Permissive license embedded in the repository's README; no dedicated `LICENSE` file |
| `python.json` | Python | [MagicStack/MagicPython](https://github.com/MagicStack/MagicPython) | MIT License, Copyright MagicStack Inc. |
| `typescript.json` | TypeScript | [microsoft/TypeScript-TmLanguage](https://github.com/microsoft/TypeScript-TmLanguage) | MIT License, Copyright Microsoft Corporation |
| `tsx.json` | TypeScript React (TSX), and reused for plain JSX | [microsoft/TypeScript-TmLanguage](https://github.com/microsoft/TypeScript-TmLanguage) | MIT License, Copyright Microsoft Corporation |

## Theme color attribution

`lib/highlighting/engine/scope_theme.dart`'s rule table is derived
mechanically from the real "One Dark Pro" VS Code theme's own `tokenColors`,
fetched from [`shiki`](https://github.com/shikijs/shiki)'s bundled copy
(`cdn.jsdelivr.net/npm/shiki@0.14.1/themes/one-dark-pro.json`), a faithful,
CDN-hosted copy of the
[`binaryify/OneDark-Pro`](https://github.com/Binaryify/OneDark-Pro) Visual
Studio Code extension (MIT License, Copyright Binaryify): a one-off script
resolved, for every distinct scope string this project's grammars can
produce, which of that theme's real rules wins under real TextMate
scope-selector matching, then grouped scopes into this project's own
`EditorSyntaxTheme` fields (`tag`, `attribute`, and so on) by which of that
theme's colors they resolved to. No color value from that theme is shipped;
only this grouping is.

`EditorSyntaxTheme.everforestDark` likewise takes its colors from the real
"Everforest Dark" theme (MIT License, Copyright sainnhe), from
[`sainnhe/everforest-vscode`](https://github.com/sainnhe/everforest-vscode)'s
own `themes/everforest-dark.json`.

## Why JSX uses the TSX grammar

`microsoft/TypeScript-TmLanguage` publishes `TypeScript.tmLanguage` and
`TypeScriptReact.tmLanguage` only; it has no standalone plain-JavaScript/JSX
variant. The TSX grammar (`source.tsx`) is a strict syntactic superset of
JSX: everything it additionally recognizes is optional TypeScript type
annotation syntax that never appears in valid JSX source, so it tokenizes
JSX files correctly. `jsx` and `tsx` therefore both load `tsx.json` in
`lib/highlighting/engine/language_registry.dart`.

## Engine feature coverage

`lib/highlighting/engine/` implements the subset of the TextMate grammar
specification these six grammars actually use: `match`, `begin`/`end` regions
with `captures`/`beginCaptures`/`endCaptures` (including captures with
`patterns` of their own), `contentName`, nested `patterns`, nested
`repository` scopes, `include` (repository, `$self`, `$base`, and cross-grammar
includes such as HTML's `source.css`/`source.js`), backreferences (`\1`-`\9`)
in `end` patterns, and `$1`-`$9` interpolation in `name`/`contentName`. None
of the six grammars use `while` rules, `applyEndPatternLast`, or TextMate
injections beyond one low-value HTML rule that flags a stray `<` as invalid
(intentionally not implemented; see `engine/language_registry.dart`), so those
features are out of scope.

Dart's `RegExp` does not support every construct Oniguruma (the regex engine
TextMate grammars are written against) does. `lib/highlighting/engine/free_spacing.dart`
and `search_anchor.dart` translate the constructs these six grammars actually
rely on into Dart-compatible equivalents before compiling: inline `(?i)`/
`(?x)` mode flags (including a pattern re-asserting `(?x)` partway through,
and the scoped `(?ix:...)` form), atomic groups (`(?>...)`), the one
possessive quantifier in use (`\s*+`), POSIX bracket expressions
(`[:alnum:]` and similar, used well over 800 times across TypeScript and
TSX), Unicode property classes and code points (`\p{L}`, `\x{10000}`, compiled
in Dart's Unicode mode), and the `\G` anchor (bound to the position its
enclosing region's own `begin` match ended at, exactly as Oniguruma defines it,
with two usage shapes: bare/lookbehind-prefixed `\G`, and the `(?!\G)` idiom
many of these grammars use to mean "stop as soon as anything has been
consumed"). One Python docstring pattern's `\G` usage nests too deeply for the
anchor model above, so its `\G` is simply dropped. A pattern that still fails to
compile is replaced with one that never matches and logged once, the same
graceful-degradation approach used throughout the rest of the editor.

`lib/highlighting/engine/javascript_function_calls.dart` corrects a few of the
JavaScript grammar's scopes after loading it; `javascript.json` itself is
unchanged.
