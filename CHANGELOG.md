### 5.0.0

#### Breaking changes and migration

- Replace the `syntax_highlight`-based highlighter with an in-house TextMate grammar engine. Removed the `syntax_highlight` dependency and the now-unused `TextMateHighlighterRegistry.sanitizeGrammar`, `.patchHtmlGrammarForEmbeddedLanguages`, `.patchJavaScriptGrammarForFunctionCalls`, and `.patchCssGrammarForSelectors` test hooks, which were tied to that implementation.
- Removed `EditorSyntaxTheme.atomOneDark`. The default theme, used when `syntaxTheme` is omitted, is now `EditorSyntaxTheme.everforestDark`'s soft green palette; pass an explicit `EditorSyntaxTheme` (or build one with `.copyWith`) for different colors.
- `EditorSyntaxTheme` has a new required `invalid` color, for deprecated or illegal syntax such as an unclosed CSS string. Themes built with the constructor must supply it; those built with `.copyWith` need no change.

#### Added and fixed

- Add TypeScript, TSX, and JSX syntax highlighting alongside HTML, CSS, JavaScript, and Python, all through the new engine (`lib/highlighting/engine/`).
- Highlight incrementally: an edit re-tokenizes and re-renders only the lines it could have changed, rather than the whole document. Add `TextMateHighlighterRegistry.highlighterFor` for callers that keep one incremental highlighter per document.
- Highlight every language with the same grammars as VS Code. In CSS, `flex`, `grid`, `var()`, custom properties and other modern syntax are now recognized; in JavaScript, variables, parameters and properties are.
- Color names in JavaScript, TypeScript, JSX and TSX, also in the scripts of an HTML page, by what they are: a name declared with `const` is a constant everywhere it is used, and a function or class keeps its color where it is passed by name. The editor reads this from the open file itself and follows the rules of VS Code. What only a library or another file could tell, such as which properties of an event are read-only, keeps the grammar's color.
- Highlight the regions of a file as parts of it. An editable region inside a `<script>`, a `<style>` or a comment that starts above it now has the right colors.
- Color Python names by what they are: functions, classes, modules, variables, parameters and constants, also where they are used rather than defined, and across the regions of one file. The editor reads this from the open file itself, without a language server, and follows the rules of VS Code's Python extension. A name that the file doesn't explain, such as one from `import *`, keeps the grammar's color.
- Recognize names with letters outside ASCII, such as `café` and `名前`.
- Highlight `${...}` inside JavaScript template literals, and JavaScript inside HTML `on...` attributes.
- Group code into colors the way VS Code's default theme does, with seven new, optional `EditorSyntaxTheme` colors. Themes that don't set one use another of their colors instead:
  - `property`, for CSS property names (`color`, `--main`): `variable`.
  - `selector`, for CSS selectors (`h2`, `.card`): `tag`.
  - `controlKeyword`, for `if`, `return`, `import` and `@media`: `keyword`.
  - `constant`, for names declared with `const`: `type`.
  - `regexp`, for regular expressions: `string`.
  - `escape`, for escapes such as `\n`: `operator`.
  - `tagPunctuation`, for the `<` and `>` around tags: `punctuation`.
- Add `EditorSyntaxTheme.everforestDark`, a soft green palette taken from the real "Everforest Dark" theme (see `assets/grammars/ATTRIBUTION.md`).
- `EditorState.undo()` and `.redo()` now work in every language, acting on whichever region is currently focused. They previously did nothing outside Python.
- Suggest the rest of a word in the code itself, faintly and with a small button after it. A tap on either completes the word. The suggestions are the names in the open document, common words of its language, and closing tags. What always comes after a word is added too: the dot after `console`, and the brackets of a function with the cursor in between. After the name of a tag comes the end of it and its closing tag, and after the name of an attribute `=""`. When typing stops before closing code, the same button takes the cursor past it: a bracket, a quote, a tag, or the row that closes a block. After a value in CSS it adds the `;`. Brackets, quotes and backticks also get their closing one while typing in JavaScript, TypeScript, CSS and HTML, as in Python. They are off by default: set `EditorOptions.showSuggestions` to show them, `suggestionColor` to change how faint they are, and `suggestionLabel` and `stepLabel` to translate what a screen reader says.
- With the bold text setting of the phone, long lines no longer continue on a second row.

### 4.1.0

#### Added and fixed

- Add indentation guides with configurable size, color and style, active Python block highlighting, and continuity across blank lines and editable regions. Guides are enabled by default; set `showIndentGuides: false` to hide them.
- Preserve indentation on Enter and move Backspace to the previous indentation stop. Python editing also supports lexical block detection, bracket pairing, Tab/dedent, indentation-aware paste and whitespace conversion; JavaScript, CSS and JSON use basic opening-delimiter detection.
- Export `PythonIndentOptions`, `RegionPosition` and `TextFieldData` from the public library, and expose Python editing commands through `EditorState` for host controls. Use `paste(text, reindent: false)` to preserve pasted indentation.
- Group adjacent Python typing into undo steps and support Ctrl and Cmd undo/redo shortcuts. Limit history to 100 entries and 2 MiB per region and direction.
- Preserve IME composition, multi-character commits, protected regions and pending edits while deferred large-file input and Python analysis are processed in order.
- Align guides, gutter numbers and active-row highlights with native text layout, including horizontal scrolling, empty rows and accessibility text scaling. Expose line-number accessibility labels.
- Reuse line-width measurements, native row geometry, guide painters and incremental lexical models; coalesce Python analysis through one reusable worker.
- Remove unused chunked-analysis and storage-statistics helpers, reuse the shared render lookup and remove the unused `flutter_lints` development dependency.
- Remove the separate example app and exclude development tests and fixtures from the published package.

#### Editing behavior

- Python editors support pinch zoom. `EditorState.getTextHeight` includes the current zoom and returns nominal typography height; actual row positions come from native text layout.
- Moving the Python caret off a whitespace-only row removes that row's whitespace and emits a text change. Hosts should continue saving through the text-change streams.
- `EditorOptions.indentSize` must be positive and throws `ArgumentError` for invalid values. `PythonIndentOptions` validates indentation settings with assertions.

### 4.0.0

#### Breaking changes and migration

- Require Flutter 3.29.0 or later.
- `EditorOptions` and `EditorRegionOptions` are now immutable. Replace field assignments with `copyWith`, then rebuild the editor. Passing `null` explicitly clears a nullable option; omitting it retains the current value.
- Invalid typography values now throw `ArgumentError` in all builds: `fontSize` and `lineHeight` must be finite and positive, and `linebarWidth` must be finite and nonnegative.
- Removed the public `EditorState` implementation helpers `currentFileName`, `updateLineCount`, `handleFileInit`, `handleRegionFields`, `editorView`, `editorField`, and `linecountBar`. Read `Editor.path` for the file name, and rebuild `Editor` with the new `path`, `defaultValue`, or region boundaries to load different content. Use the `Editor` widget to render the complete editor; its gutter and fields are now internal.
- Removed the unused `EditorState.getFontSize` helper. Use `MediaQuery.textScalerOf(context).scale(options.fontSize)` when a host needs the scaled font size.
- `EditorState.getTextHeight` now uses `EditorOptions.fontSize` when its optional `fontSize` argument is omitted. It returns the scaled row height, including `EditorOptions.lineHeight`, rather than measuring a glyph. Pass an explicit `fontSize` if the host needs a different size.
- The `EditorState` text and scroll controllers are now `final` and owned and disposed by the editor. Do not replace or dispose them. Existing controller reads and updates remain available; toolbar integrations can continue using `textfieldData`.
- Removed the unused `Linebar`, `LinebarState`, and `Linebar.calculateTextSize` from `lib/editor/linebar.dart`. They were not exported by `phone_ide.dart`, but consumers importing that file directly must remove those imports. Use `EditorOptions.showLinebar` and the gutter options for the built-in gutter, or `TextPainter` for independent text measurement.
- Code rows now use a fixed strut with a default `lineHeight` of `1.5` and honor accessibility text scaling. Review fixed-height host layouts, and set `EditorOptions.fontSize` and `lineHeight` explicitly when matching existing designs.
- Host `InputDecorationTheme` no longer styles code fields. Configure editor, region, caret, selection, and gutter colors through `EditorOptions` and `EditorRegionOptions` instead. The default gutter border remains `#888888`; set `linebarBorderColor` to customize or hide it.
- Taps on unused editor space or the gutter now focus the main editable field. Focus changes no longer emit `onTextChange` or `editableRegion`; use `textfieldData` for focus/controller notifications and the text streams only for actual edits.
- Read-only editors reject toolbar/controller text mutations as well as keyboard edits. To replace read-only content, rebuild with a new `defaultValue`.

#### Added and fixed

- Add `EditorSyntaxTheme.atomOneDark` and `copyWith` for building custom palettes.
- Preserve transparency in custom syntax colors, including colors with identical RGB values and different alpha.
- Update the active-line highlight independently of document layout on cursor movement; cache horizontal width measurements until content or typography changes.
- Preserve source line numbering around empty editable regions. Hide decorative gutter numbers from accessibility navigation.
- Cover large documents, read-only toolbar input, initialization races, reseeding, subscription disposal, and active highlights after blur with behavior tests.
- Add per-editor syntax, caret, selection, and active-line styling.
- Add an optional leading border that spans the full editable region as it grows.
- Focus the main editable field when tapping unused editor space or the gutter.
- Add Python highlighting and preserve IME composing underlines.
- Isolate code fields from host form decoration and replace gutter fields with text.
- Keep source and gutter rows aligned with accessibility text scaling and horizontal scrolling.
- Preserve edits and stream connections during live theme changes; stop reporting focus as a code edit.

### 3.0.0
- feat: adds TextMate syntax highlighting for `html`, `css`, and `javascript`, including embedded styles/scripts inside HTML.
- refactor: replaces `highlight` and `flutter_highlight` with `syntax_highlight`.
- fix: falls back to plain text when highlighter initialization fails so the editor remains usable.
- test: adds coverage for highlighting behavior and fallback paths.

### 2.0.1
- fix: having multiple editors at once will now have the correct highlighting for both editors

### 2.0.0

- feat: adds support to make the editor read-only.
- feat: adds support to make the editor take minium height instead of full height.
- feat: adds support to hide the line gutter.
- refactor: `filteTextStream` as it is no longer needed use `defaultValue` instead.
- refactor: changes `editorBackgroundColor` to `backgroundColor`.
- refactor: removes `hasRegion` just supply a `region` to the editor if you want to use it.
- fix: gets rid of `condition` a relic from the past.

### 1.5.1

- fixes a bug where the line gutter is not aligned with the editor when switching to another file.
- fixes a bug that inserted an extra blank line when switching to a file without an editable region.
- fixes a bug where the previous file would be displayed for a couple of
  millisecond when switching to another file.

### 1.5.0

- feat added a new stream that returns the text in the editable region.

### 1.4.0+1

- feat added the option to choose another font family.

### 1.3.0+1

- fixes a bug where smart quotes are inserted into the editor for IOS devices
- feat added a text controller stream to the editor which allows for the editor to be controlled from outside the editor based on which controller is focused.

### 1.2.4+1

- fixes a bug where the linecount is highlighted for JavaScript files
- fixes a bug where the linecount is being incorrectly displayed for single line content.
- fixes a bug where single line files are not being displayed in the editor.

### 1.2.3+1

- fixes a bug where the linecount does not align with the editor text in Flutter 3.16

### 1.2.2+1

- fixes a bug where the editable region starts at the beginning of the file in the scrollcontroller.

### 1.2.1+1

- made phoneIDE package compatible with Flutter 3.10

### 1.2.0+1

- fixes top-padding when no region field is present in any way.
- fixes scrolling beyond the list boundary for vertical and horizontal listview
- feat before and after fields will no longer be present when there is no text present. (When a region field is present)
- fixes out of index bug, which was caused by the scroll controller function which tried to split on an index which did not exist if the line count was one or less.

### 1.1.1+1

- fixes smart quoutes being inserted into the editor for IOS devices

### 1.1.0+1

- creates an example for the phoneIDE package

### 1.0.4+1

- fixes a bug where the linebanr does not correctly align with top of the editor

### 1.0.3+1

- fixes a bug where the linebar displays the incorrect amount of line numbers
- fixes a bug where the linebar does not scroll with the editor

### 1.0.2+1

- removes test file
- removes redundant options
- updated applicationId from `com.phone.ide` to `org.freecodecamp.phone_ide`

### 1.0.1+1

- updated `readme.md` to use right package name.

### 1.0.0+1

- removes file system
- removes file explorer
- removes highlight enums and history enums, which where no longer used
- removes directory model
- removes html package
- removes path_provider
- changes name from `flutter_code_editor` to `phone_ide`
- changes the default color of the editor text to white
- changes the circular progress indicator to "open file"
- updated `compileSDKversion` from 31 to 33
- updated `readme.md` to use the new example
- creates a library file which imports all separate files
- creates a good example `main.dart` file.
