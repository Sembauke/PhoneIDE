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
- Replace the `syntax_highlight`-based highlighter with an in-house TextMate grammar engine. Removed the `syntax_highlight` dependency and the now-unused `TextMateHighlighterRegistry.sanitizeGrammar`, `.patchHtmlGrammarForEmbeddedLanguages`, `.patchJavaScriptGrammarForFunctionCalls`, and `.patchCssGrammarForSelectors` test hooks, which were tied to that implementation.
- Removed `EditorSyntaxTheme.atomOneDark`. The default theme, used when `syntaxTheme` is omitted, is now `EditorSyntaxTheme.everforestDark`'s soft green palette; pass an explicit `EditorSyntaxTheme` (or build one with `.copyWith`) for different colors.

#### Added and fixed

- Rebuild `scope_theme.dart`'s scope-to-color rules from the real "One Dark Pro" VS Code theme's own color data (see `assets/grammars/ATTRIBUTION.md`), so highlighting groups scopes the way that theme's own rules actually do rather than by approximation; add an `invalid` color for deprecated/illegal syntax (e.g. a non-standard CSS color name like `burlywood`), which the real theme colors apart from every other category.
- Fix a tokenizer bug where a grammar rule naming more than one scope at once (space-separated in its `name`/`contentName`, as several Python, TypeScript, and TSX rules do) applied only the first as a single combined scope instead of each as its own entry in the scope stack, which could pick the wrong color for those tokens.
- Fix the in-house highlighting engine loading no grammars, and silently falling back to plain text, when this package is used as a dependency rather than run as its own project (e.g. its own tests and example app) -- Flutter serves a dependency's bundled assets under a `packages/phone_ide/` prefix that the engine wasn't trying.
- Add `EditorState.undo()` and `.redo()`, acting on whichever region is currently focused, backed by Flutter's `UndoHistoryController` per region. Export `TextFieldData` from `phone_ide.dart` so hosts can reference it directly.
- Add TypeScript, TSX, and JSX syntax highlighting alongside HTML, CSS, JavaScript, and Python, all through the new in-house engine (`lib/highlighting/engine/`), which tokenizes incrementally so an edit only re-renders the lines it could plausibly have changed. Add `TextMateHighlighterRegistry.highlighterFor` for callers (such as `TextEditingControllerIDE`) that want to keep one incremental highlighter per document rather than re-tokenize from scratch on every call.
- Fix `IncrementalHighlighter` reusing stale cached tokens when a single update changed more than one separate stretch of a document (e.g. a paste, or any caller that sets the full text in one go rather than one keystroke at a time), which could crash or silently mis-highlight everything after the first changed line.
- Cache each line's rendered `TextSpan` and only rebuild the ones an edit actually re-tokenized, instead of rebuilding the whole document's spans on every keystroke; an edit deep in a large file now costs what the edit itself changed, not the file's size.
- Add `EditorSyntaxTheme.copyWith` for building custom palettes.
- Add `EditorSyntaxTheme.everforestDark`, a soft green palette taken from the real "Everforest Dark" theme (see `assets/grammars/ATTRIBUTION.md`), and make it the default theme used when `syntaxTheme` is omitted.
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
