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
  'clearInterval', 'fetch', 'alert', 'prompt', 'confirm',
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
  '__init__', '__str__', '__repr__', '__name__',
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
const _borderStyles = ['solid', 'dashed', 'dotted', 'none', 'double'];

const cssValues = {
  'color': _colors,
  'background-color': _colors,
  'background': _colors,
  'border': [..._borderStyles, ..._colors],
  'border-color': _colors,
  'border-style': _borderStyles,
  'display': ['flex', 'grid', 'block', 'inline-block', 'none', 'inline'],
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
  'grid-template-columns': ['repeat', 'minmax', 'auto'],
  'grid-template-rows': ['repeat', 'minmax', 'auto'],
};

const cssCommonValues = [
  'auto', 'none', 'inherit', 'initial', 'important', 'calc', 'solid', 'center', //
];

const htmlTags = [
  'div', 'section', 'main', 'button', 'input', 'label', 'form', 'span', //
  'header', 'footer', 'article', 'aside', 'nav', 'strong', 'script', 'style',
  'link', 'meta', 'title', 'head', 'body', 'html', 'table', 'thead', 'tbody',
  'textarea', 'select', 'option', 'fieldset', 'legend', 'figure',
  'figcaption', 'img', 'video', 'audio', 'source', 'iframe', 'blockquote',
  'code', 'details', 'summary', 'dialog', 'canvas', 'template', 'time',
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
];
