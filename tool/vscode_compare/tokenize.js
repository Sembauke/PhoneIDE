// Highlights files with the engine, grammars and theme of the VS Code that is
// installed on this computer, for test/engine/vscode_real_files_test.dart to
// compare with:
//
//   node tokenize.js VSCODE_APP_FOLDER WORK_FOLDER LIST OUTPUT
//
// LIST has a language, a tab and a path on every line. OUTPUT gets an `F` line
// for each file and then, for each of its lines, `<start>:<n>` for every token,
// where n is a line number in OUTPUT.styles: a color and the token's scopes.
'use strict';
const fs = require('fs');
const path = require('path');

const [app, work, list, output] = process.argv.slice(2);

const grammars = {
  'text.html.derivative': 'html/syntaxes/html-derivative.tmLanguage.json',
  'text.html.basic': 'html/syntaxes/html.tmLanguage.json',
  'source.css': 'css/syntaxes/css.tmLanguage.json',
  'source.js': 'javascript/syntaxes/JavaScript.tmLanguage.json',
  'source.js.jsx': 'javascript/syntaxes/JavaScriptReact.tmLanguage.json',
  'source.ts': 'typescript-basics/syntaxes/TypeScript.tmLanguage.json',
  'source.tsx': 'typescript-basics/syntaxes/TypeScriptReact.tmLanguage.json',
  'source.python': 'python/syntaxes/MagicPython.tmLanguage.json',
  'source.regexp.python': 'python/syntaxes/MagicRegExp.tmLanguage.json',
};
const languages = {
  html: 'text.html.derivative',
  css: 'source.css',
  javascript: 'source.js',
  jsx: 'source.js.jsx',
  typescript: 'source.ts',
  tsx: 'source.tsx',
  python: 'source.python',
};

/** Copies a package out of the archive that VS Code keeps its packages in. */
function unpack(name) {
  const archive = path.join(app, 'node_modules.asar');
  const plain = path.join(app, 'node_modules', name);
  if (fs.existsSync(plain)) return plain;
  const target = path.join(work, name);
  const file = fs.openSync(archive, 'r');
  const head = Buffer.alloc(16);
  fs.readSync(file, head, 0, 16, 0);
  const json = Buffer.alloc(head.readUInt32LE(12));
  fs.readSync(file, json, 0, json.length, 16);
  const base = 8 + head.readUInt32LE(4);
  (function copy(node, to, from) {
    if (node.files) {
      fs.mkdirSync(to, { recursive: true });
      for (const [child, entry] of Object.entries(node.files)) {
        copy(entry, path.join(to, child), path.join(from, child));
      }
    } else if (node.unpacked) {
      fs.copyFileSync(path.join(archive + '.unpacked', from), to);
    } else {
      const data = Buffer.alloc(node.size);
      fs.readSync(file, data, 0, data.length, base + Number(node.offset));
      fs.writeFileSync(to, data);
    }
  })(JSON.parse(json).files[name], target, name);
  return target;
}

function find(folder, name) {
  for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
    const full = path.join(folder, entry.name);
    const found = entry.isDirectory() ? find(full, name) : entry.name === name;
    if (found) return entry.isDirectory() ? found : full;
  }
}

/** Themes are JSON with comments, and build on each other. */
function readTheme(file) {
  const theme = new Function(`return (${fs.readFileSync(file, 'utf8')})`)();
  const base = theme.include
    ? readTheme(path.join(path.dirname(file), theme.include))
    : { colors: {}, tokenColors: [] };
  return {
    colors: { ...base.colors, ...theme.colors },
    tokenColors: [...base.tokenColors, ...(theme.tokenColors ?? [])],
  };
}

async function main() {
  const textmate = require(unpack('vscode-textmate'));
  const oniguruma = unpack('vscode-oniguruma');
  const onig = require(oniguruma);
  const wasm = fs.readFileSync(find(oniguruma, 'onig.wasm'));
  await onig.loadWASM(new Uint8Array(wasm).buffer);

  const extensions = path.join(app, 'extensions');
  const theme = readTheme(
    path.join(extensions, 'theme-defaults/themes/dark_modern.json'));
  const registry = new textmate.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: (sources) => new onig.OnigScanner(sources),
      createOnigString: (text) => new onig.OnigString(text),
    }),
    loadGrammar: async (scope) => {
      if (!grammars[scope]) return null;
      const file = path.join(extensions, grammars[scope]);
      return textmate.parseRawGrammar(fs.readFileSync(file, 'utf8'), file);
    },
    theme: {
      settings: [
        { settings: { foreground: theme.colors['editor.foreground'],
                      background: theme.colors['editor.background'] } },
        ...theme.tokenColors,
      ],
    },
  });

  const styles = new Map();
  const out = fs.openSync(output, 'w');
  for (const entry of fs.readFileSync(list, 'utf8').trim().split('\n')) {
    const [language, file] = entry.split('\t');
    const grammar = await registry.loadGrammar(languages[language]);
    const colors = registry.getColorMap();
    const lines = [`F${file}`];
    let state = textmate.INITIAL;
    for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
      const { tokens, ruleStack } = grammar.tokenizeLine(line, state);
      const painted = grammar.tokenizeLine2(line, state).tokens;
      state = ruleStack;
      const row = [];
      let at = 0;
      let last = -1;
      for (const { startIndex, scopes } of tokens) {
        if (startIndex >= line.length) break;
        while (at + 2 < painted.length && painted[at + 2] <= startIndex) at += 2;
        const color = colors[(painted[at + 1] >>> 15) & 511];
        const style = `${color} ${scopes.slice(1).join(' ')}`;
        if (!styles.has(style)) styles.set(style, styles.size);
        const number = styles.get(style);
        if (number !== last) row.push(`${startIndex}:${number}`);
        last = number;
      }
      lines.push(row.join(' '));
    }
    fs.writeSync(out, lines.join('\n') + '\n');
  }
  fs.closeSync(out);
  fs.writeFileSync(output + '.styles', [...styles.keys()].join('\n'));
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
