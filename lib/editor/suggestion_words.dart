/// The words that can be suggested in each language. The first that fits is
/// the one that is offered, so those that are used most come first.
library;

const javaScriptWords = [
  'const', 'let', 'function', 'return', 'console', 'document', 'if', 'else', //
  'for', 'while', 'true', 'false', 'null', 'undefined', 'this', 'new', 'class',
  'constructor', 'extends', 'super', 'import', 'export', 'default', 'from',
  'async', 'await', 'try', 'catch', 'finally', 'throw', 'switch', 'case',
  'break', 'continue', 'typeof', 'instanceof', 'delete', 'static', 'var',
  'Math', 'Number', 'String', 'Array', 'Object', 'Boolean', 'Date', 'Promise',
  'JSON', 'Map', 'Set', 'RegExp', 'Error', 'parseInt', 'parseFloat', 'isNaN',
  'window', 'localStorage', 'setTimeout', 'setInterval', 'clearTimeout',
  'clearInterval', 'fetch', 'alert', 'prompt', 'confirm', 'do', 'in', 'of',
];

const typeScriptTypes = [
  'string', 'number', 'boolean', 'void', 'null', 'undefined', 'any', //
  'unknown', 'never', 'object', 'Array', 'Promise', 'Record', 'Partial',
  'Readonly', 'Pick', 'Omit', 'Map', 'Set', 'Date', 'Error', 'HTMLElement',
  'HTMLInputElement', 'HTMLButtonElement', 'Event',
];

/// By what is before the dot. The empty name is for anything else.
const javaScriptMembers = {
  'console': ['log', 'error', 'warn', 'table'],
  'document': [
    'querySelector', 'getElementById', 'querySelectorAll', 'createElement', //
    'addEventListener', 'body', 'getElementsByClassName', 'title',
  ],
  'Math': [
    'random', 'floor', 'round', 'max', 'min', 'ceil', 'abs', 'sqrt', 'pow', //
    'trunc', 'PI',
  ],
  'Object': ['keys', 'entries', 'values', 'assign', 'freeze', 'fromEntries'],
  'Array': ['isArray', 'from', 'of'],
  'JSON': ['stringify', 'parse'],
  'Number': ['isInteger', 'parseFloat', 'parseInt', 'isNaN'],
  'localStorage': ['getItem', 'setItem', 'removeItem', 'clear'],
  'Promise': ['all', 'resolve', 'reject', 'race'],
  '': [
    'length', 'addEventListener', 'textContent', 'push', 'map', 'filter', //
    'forEach', 'includes', 'innerHTML', 'innerText', 'classList', 'style',
    'value', 'join', 'split', 'slice', 'splice', 'reduce', 'replace', 'find',
    'indexOf', 'toString', 'toLowerCase', 'toUpperCase', 'toFixed', 'trim',
    'appendChild', 'querySelector', 'preventDefault', 'target', 'sort',
    'some', 'every', 'reverse', 'concat', 'pop', 'shift', 'unshift',
    'findIndex', 'flat', 'fill', 'startsWith', 'endsWith', 'charAt',
    'charCodeAt', 'padStart', 'repeat', 'replaceAll', 'test', 'match', 'then',
    'catch', 'finally', 'remove', 'setAttribute', 'getAttribute', 'toggle',
    'contains', 'prototype', 'hasOwnProperty',
  ],
};

const pythonWords = [
  'print', 'def', 'return', 'if', 'elif', 'else', 'for', 'while', 'in', //
  'range', 'len', 'True', 'False', 'None', 'self', 'class', 'import', 'from',
  'input', 'int', 'str', 'float', 'list', 'dict', 'set', 'tuple', 'bool',
  'and', 'or', 'not', 'is', 'lambda', 'with', 'open', 'try', 'except',
  'finally', 'raise', 'pass', 'break', 'continue', 'yield', 'assert',
  'global', 'nonlocal', 'async', 'await', 'enumerate', 'zip', 'sorted', 'sum',
  'min', 'max', 'abs', 'round', 'map', 'filter', 'reversed', 'any', 'all',
  'isinstance', 'type', 'super', 'property', 'staticmethod', 'classmethod',
  'ValueError', 'TypeError', 'KeyError', 'IndexError', 'Exception',
  '__name__', 'as', 'del',
];

const pythonMethods = [
  '__init__', '__str__', '__repr__', '__len__', '__eq__', '__add__', //
  '__iter__', '__next__', '__getitem__', '__enter__', '__exit__',
];

const pythonModules = [
  'random', 'math', 'datetime', 'json', 'time', 'os', 'sys', 're', 'string', //
  'collections', 'itertools', 'functools', 'csv', 'typing', 'unittest', 'copy',
  'statistics', 'pathlib', 'sqlite3', 'requests', 'numpy', 'pandas',
  'matplotlib', 'flask', 'dataclasses', 'abc', 'enum',
];

const pythonMembers = {
  'math': ['sqrt', 'floor', 'ceil', 'pi', 'pow', 'log', 'sin', 'cos'],
  'random': ['randint', 'choice', 'shuffle', 'random', 'sample', 'uniform'],
  '': [
    'append', 'join', 'split', 'format', 'items', 'keys', 'values', 'get', //
    'lower', 'upper', 'strip', 'replace', 'pop', 'insert', 'remove', 'extend',
    'sort', 'reverse', 'index', 'count', 'find', 'startswith', 'endswith',
    'isdigit', 'isalpha', 'title', 'capitalize', 'update', 'add', 'copy',
    'clear', 'read', 'write', 'close',
  ],
};

const cssProperties = [
  'color', 'background-color', 'background', 'width', 'height', 'margin', //
  'padding', 'display', 'font-size', 'font-family', 'font-weight', 'border',
  'border-radius', 'text-align', 'justify-content', 'align-items', 'position',
  'top', 'left', 'right', 'bottom', 'flex-direction', 'flex-wrap', 'flex',
  'gap', 'grid-template-columns', 'grid-template-rows', 'grid-column',
  'grid-row', 'grid-area', 'grid-template-areas', 'max-width', 'min-width',
  'max-height', 'min-height', 'margin-top', 'margin-bottom', 'margin-left',
  'margin-right', 'padding-top', 'padding-bottom', 'padding-left',
  'padding-right', 'line-height', 'letter-spacing', 'text-decoration',
  'text-transform', 'box-shadow', 'box-sizing', 'overflow', 'opacity',
  'transform', 'transition', 'animation', 'cursor', 'z-index', 'object-fit',
  'list-style-type', 'list-style', 'float', 'clear', 'visibility',
  'vertical-align', 'white-space', 'background-image', 'background-size',
  'background-position', 'background-repeat', 'border-color', 'border-style',
  'border-width', 'border-bottom', 'border-top', 'border-left', 'border-right',
  'border-collapse', 'align-self', 'align-content', 'justify-self', 'filter',
  'font-style', 'text-shadow', 'text-indent', 'outline', 'content', 'aspect-ratio',
];

const _alignments = [
  'center', 'space-between', 'space-around', 'space-evenly', 'flex-start', //
  'flex-end', 'stretch', 'start', 'end',
];
const _colors = [
  'black', 'white', 'red', 'green', 'blue', 'yellow', 'orange', 'purple', //
  'gray', 'pink', 'brown', 'transparent', 'lightblue', 'lightgray', 'darkblue',
  'navy', 'teal', 'crimson', 'tomato', 'gold', 'silver', 'coral', 'salmon',
  'whitesmoke', 'linear-gradient',
];
const _sizes = ['auto', 'fit-content', 'max-content', 'min-content', 'calc'];
const _borderStyles = ['solid', 'dashed', 'dotted', 'none', 'double'];

const cssValues = {
  'color': _colors,
  'background-color': _colors,
  'background': _colors,
  'border': [..._borderStyles, ..._colors],
  'border-color': _colors,
  'border-style': _borderStyles,
  'display': [
    'flex', 'grid', 'block', 'inline-block', 'none', 'inline', //
    'inline-flex', 'inline-grid',
  ],
  'justify-content': _alignments,
  'align-items': _alignments,
  'align-content': _alignments,
  'align-self': _alignments,
  'position': ['relative', 'absolute', 'fixed', 'sticky', 'static'],
  'flex-direction': ['column', 'row', 'column-reverse', 'row-reverse'],
  'flex-wrap': ['wrap', 'nowrap', 'wrap-reverse'],
  'text-align': ['center', 'left', 'right', 'justify'],
  'font-weight': ['bold', 'normal', 'bolder', 'lighter'],
  'font-style': ['italic', 'normal', 'oblique'],
  'font-family': [
    'sans-serif', 'serif', 'monospace', 'Arial', 'Helvetica', 'Verdana', //
    'Georgia', 'Tahoma', 'cursive', 'system-ui',
  ],
  'text-decoration': ['none', 'underline', 'line-through'],
  'text-transform': ['uppercase', 'lowercase', 'capitalize', 'none'],
  'box-sizing': ['border-box', 'content-box'],
  'overflow': ['hidden', 'auto', 'scroll', 'visible'],
  'cursor': ['pointer', 'default', 'not-allowed', 'grab'],
  'object-fit': ['cover', 'contain', 'fill'],
  'transform': ['translate', 'rotate', 'scale', 'translateX', 'translateY'],
  'list-style-type': ['none', 'square', 'circle', 'decimal'],
  'white-space': ['nowrap', 'pre', 'normal', 'pre-wrap'],
  'width': _sizes,
  'height': _sizes,
  'max-width': _sizes,
  'max-height': _sizes,
  'min-width': _sizes,
  'min-height': _sizes,
  'flex-basis': _sizes,
  'margin': ['auto'],
  'margin-top': ['auto'],
  'margin-bottom': ['auto'],
  'margin-left': ['auto'],
  'margin-right': ['auto'],
  'top': ['auto'],
  'left': ['auto'],
  'right': ['auto'],
  'bottom': ['auto'],
  'border-top': [..._borderStyles, ..._colors],
  'border-bottom': [..._borderStyles, ..._colors],
  'border-left': [..._borderStyles, ..._colors],
  'border-right': [..._borderStyles, ..._colors],
  'outline': [..._borderStyles, ..._colors],
  'box-shadow': ['inset', 'none', ..._colors],
  'text-shadow': ['none', ..._colors],
  'background-image': ['linear-gradient', 'radial-gradient', 'none'],
  'background-size': ['cover', 'contain', 'auto'],
  'background-position': ['center', 'top', 'bottom', 'left', 'right'],
  'background-repeat': ['no-repeat', 'repeat', 'repeat-x', 'repeat-y'],
  'justify-self': ['center', 'stretch', 'start', 'end'],
  'place-items': ['center', 'stretch', 'start', 'end'],
  'vertical-align': ['middle', 'top', 'bottom', 'baseline'],
  'visibility': ['hidden', 'visible', 'collapse'],
  'float': ['left', 'right', 'none'],
  'clear': ['both', 'left', 'right', 'none'],
  'font-size': ['large', 'medium', 'small', 'larger', 'smaller'],
  'list-style': ['none', 'square', 'circle', 'decimal'],
  'border-collapse': ['collapse', 'separate'],
  'transition': [
    'background-color', 'color', 'opacity', 'transform', 'all', 'width', //
    'height', 'linear', 'ease', 'ease-in', 'ease-out', 'ease-in-out',
  ],
  'animation': [
    'infinite', 'linear', 'alternate', 'forwards', 'ease', 'ease-in', //
    'ease-out', 'ease-in-out', 'none',
  ],
  'filter': ['blur', 'brightness', 'grayscale', 'drop-shadow', 'none'],
  'grid-template-columns': ['repeat', 'minmax', 'auto'],
  'grid-template-rows': ['repeat', 'minmax', 'auto'],
};

/// Every property takes these.
const cssCommonValues = ['inherit', 'initial', 'unset'];

const cssFunctionValues = {
  'linear-gradient': _colors,
  'radial-gradient': ['circle', 'ellipse', ..._colors],
  'repeat': ['auto-fit', 'auto-fill', 'minmax'],
};

const htmlTags = [
  'div', 'section', 'main', 'button', 'input', 'label', 'form', 'span', //
  'header', 'footer', 'article', 'aside', 'nav', 'strong', 'script', 'style',
  'link', 'meta', 'title', 'head', 'body', 'html', 'table', 'thead', 'tbody',
  'textarea', 'select', 'option', 'fieldset', 'legend', 'figure',
  'figcaption', 'img', 'video', 'audio', 'source', 'iframe', 'blockquote',
  'code', 'details', 'summary', 'dialog', 'canvas', 'template', 'time', 'li',
  'ul', 'ol', 'dl', 'dt', 'dd', 'th', 'td', 'tr', 'tfoot', 'em', 'br', 'hr',
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'pre', 'sub', 'sup', 'del', 'ins',
];

const htmlVoidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', //
  'source', 'track', 'wbr',
};

const htmlAttributes = [
  'class', 'href', 'src', 'alt', 'type', 'name', 'value', 'placeholder', //
  'style', 'target', 'title', 'action', 'method', 'width', 'height', 'rel',
  'lang', 'charset', 'content', 'onclick', 'aria-label', 'aria-hidden',
  'role', 'data-', 'colspan', 'rowspan', 'maxlength', 'minlength', 'pattern',
  'required', 'checked', 'disabled', 'readonly', 'selected', 'multiple',
  'autofocus', 'autoplay', 'controls', 'loop', 'muted', 'hidden', 'defer',
  'async', 'id', 'for',
];

/// Attributes without a value.
const htmlFlags = {
  'required', 'checked', 'disabled', 'readonly', 'selected', 'multiple', //
  'autofocus', 'autoplay', 'controls', 'loop', 'muted', 'hidden', 'defer',
  'async',
};

const jsxAttributes = [
  'className', 'onClick', 'onChange', 'onSubmit', 'value', 'type', 'name', //
  'placeholder', 'href', 'src', 'alt', 'style', 'key', 'ref', 'htmlFor',
  'disabled', 'checked', 'required', 'readOnly', 'defaultValue', 'title',
  'target', 'width', 'height', 'role', 'aria-label', 'aria-hidden',
  'onKeyDown', 'onFocus', 'onBlur', 'onMouseEnter', 'onMouseLeave', 'id',
];

/// Attributes whose value is code, not text.
final jsxCodeAttribute = RegExp(r'^(?:on[A-Z]\w*|value|style|key|ref)$');
