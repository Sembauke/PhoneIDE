# Grammar attribution

The syntax highlighting engine in `lib/highlighting/` tokenizes code using the
TextMate grammars below. All but the Python one are the JSON files Visual
Studio Code ships, reformatted but otherwise unchanged. The Python one, which
is the same grammar Visual Studio Code uses, was converted from its original
Apple property-list XML (`.tmLanguage`) form into plain JSON by
`tool/grammars/convert_plist_to_json.py`. The conversion only changes the
container format (XML plist nodes to equivalent JSON values, in the same
order); the grammar rules and their scope names are unchanged from upstream.
See `tool/grammars/sources.json` for the exact source URLs and retrieval
dates.

| File | Language(s) | Upstream source | License |
| --- | --- | --- | --- |
| `html.json`, `html_derivative.json` | HTML | [textmate/html.tmbundle](https://github.com/textmate/html.tmbundle), as shipped in Visual Studio Code 1.133.0 | Permissive license embedded in the repository's README; no dedicated `LICENSE` file |
| `css.json` | CSS | [microsoft/vscode-css](https://github.com/microsoft/vscode-css), as shipped in Visual Studio Code 1.133.0 | MIT License, Copyright (c) Microsoft Corporation |
| `javascript.json` | JavaScript | [microsoft/TypeScript-TmLanguage](https://github.com/microsoft/TypeScript-TmLanguage), as shipped in Visual Studio Code 1.133.0 | MIT License, Copyright (c) Microsoft Corporation |
| `python.json` | Python | [MagicStack/MagicPython](https://github.com/MagicStack/MagicPython) | MIT License, Copyright MagicStack Inc. |
| `typescript.json` | TypeScript | [microsoft/TypeScript-TmLanguage](https://github.com/microsoft/TypeScript-TmLanguage), as shipped in Visual Studio Code 1.133.0 | MIT License, Copyright (c) Microsoft Corporation |
| `tsx.json` | TypeScript React (TSX), and reused for plain JSX | [microsoft/TypeScript-TmLanguage](https://github.com/microsoft/TypeScript-TmLanguage), as shipped in Visual Studio Code 1.133.0 | MIT License, Copyright (c) Microsoft Corporation |

## Theme color attribution

`lib/highlighting/engine/scope_theme.dart` groups scopes into this project's own
`EditorSyntaxTheme` fields (`tag`, `attribute`, and so on) by which of them
share a color in Visual Studio Code's default "Dark Modern" theme, from
`extensions/theme-defaults` in
[microsoft/vscode](https://github.com/microsoft/vscode) (MIT License, Copyright
(c) Microsoft Corporation). No color value from that theme is used, only the
grouping.

`EditorSyntaxTheme.everforestDark` takes its colors from the real
"Everforest Dark" theme (MIT License, Copyright sainnhe), from
[`sainnhe/everforest-vscode`](https://github.com/sainnhe/everforest-vscode)'s
own `themes/everforest-dark.json`.

## Python library names

`lib/highlighting/engine/python_library.dart` lists the public names of
Python's standard library and what kind of thing each one is. It is generated
by `tool/python_names/generate_library.py` from the descriptions in
[python/typeshed](https://github.com/python/typeshed), commit
`289e5d3568961c8bcd33d01eef5b7ec5e1ad33ad` (Apache License 2.0). Only the names
and their kinds are used.

## Why JSX uses the TSX grammar

Visual Studio Code has a separate JSX grammar, but it is the TSX one with other
scope names. The TSX grammar (`source.tsx`) is a strict syntactic superset of
JSX: everything it additionally recognizes is optional TypeScript type
annotation syntax that never appears in valid JSX source, so it tokenizes
JSX files correctly. `jsx` and `tsx` therefore both load `tsx.json` in
`lib/highlighting/engine/language_registry.dart`.

## Engine feature coverage

`lib/highlighting/engine/` implements the subset of the TextMate grammar
specification these grammars actually use: `match`, `begin`/`end` regions
with `captures`/`beginCaptures`/`endCaptures` (including captures with
`patterns` of their own), `contentName`, nested `patterns`, nested
`repository` scopes, `include` (repository, `$self`, `$base`, and cross-grammar
includes such as HTML's `source.css`/`source.js` or `text.html.basic#attribute`), backreferences (`\1`-`\9`)
in `end` patterns, and `$1`-`$9` interpolation in `name`/`contentName`
(including `${1:/downcase}`), and the one kind of injection in use, HTML's rule
that flags a stray `<` as invalid. None of the grammars rely on `while` rules or
`applyEndPatternLast`, so those features are out of scope.

Dart's `RegExp` does not support every construct Oniguruma (the regex engine
TextMate grammars are written against) does. `lib/highlighting/engine/free_spacing.dart`
and `search_anchor.dart` translate the constructs these grammars actually
rely on into Dart-compatible equivalents before compiling: inline `(?i)`/
`(?x)` mode flags (including a pattern re-asserting `(?x)` partway through,
and the scoped `(?ix:...)` form), atomic groups (`(?>...)`), the one
possessive quantifier in use (`\s*+`), POSIX bracket expressions
(`[:alnum:]` and similar, used well over 800 times across TypeScript and
TSX) and `\w` and `\b`, all of which know letters outside ASCII in Oniguruma, Unicode property classes and code points (`\p{L}`, `\x{10000}`, compiled
in Dart's Unicode mode), and the `\G` anchor (bound to the position its
enclosing region's own `begin` match ended at, exactly as Oniguruma defines it,
with two usage shapes: bare/lookbehind-prefixed `\G`, and the `(?!\G)` idiom
many of these grammars use to mean "stop as soon as anything has been
consumed"). Any other use of `\G`, such as CSS's `(?:\G|^)`, is compiled twice,
once for where `\G` holds and once for everywhere else. `\A` is read as the
start of any line, and scoped `(?i:...)` groups are spelled out (`[aA]`),
because Dart doesn't always honor them. A pattern that still fails to
compile is replaced with one that never matches and logged once, the same
graceful-degradation approach used throughout the rest of the editor.

## MIT License for `css.json`, `javascript.json`, `typescript.json` and `tsx.json`

MIT License

Copyright (c) Microsoft Corporation.

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
