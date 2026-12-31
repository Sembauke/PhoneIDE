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

/// These are only used for their members, so a dot comes after them.
const javaScriptObjects = {
  'console', 'document', 'window', 'Math', 'JSON', 'localStorage', 'this', //
  'sessionStorage', 'navigator',
};
const javaScriptMemberObjects = {'classList', 'style', 'navigator', 'history'};

/// These, too, unless a new one is made.
const javaScriptClasses = {'Object', 'Array', 'Promise', 'Date', 'Number'};

/// Brackets come after these.
const javaScriptBlocks = {'if', 'for', 'while', 'switch', 'catch'};
const javaScriptFunctions = {
  'parseInt', 'parseFloat', 'isNaN', 'setTimeout', 'setInterval', //
  'clearTimeout', 'clearInterval', 'fetch', 'alert', 'prompt', 'confirm',
  'String', 'Boolean', 'super',
};

/// The members that are not functions. The other ones are.
const javaScriptProperties = {
  'length', 'body', 'title', 'documentElement', 'head', 'cookie', //
  'activeElement', 'forms', 'location', 'readyState', 'innerWidth',
  'innerHeight', 'localStorage', 'sessionStorage', 'document', 'scrollY',
  'scrollX', 'onload', 'PI', 'E', 'prototype', 'textContent', 'innerHTML',
  'innerText', 'value', 'target', 'MAX_SAFE_INTEGER', 'MIN_SAFE_INTEGER',
  'EPSILON', 'MAX_VALUE',
};

/// Nothing goes in the brackets of these.
const javaScriptWithoutValues = {
  'toLowerCase', 'toUpperCase', 'trim', 'pop', 'shift', 'reverse', //
  'preventDefault', 'random', 'groupEnd', 'toString',
};

/// These can't be a value, or a part of one.
const javaScriptStatements = {
  'const', 'let', 'var', 'return', 'if', 'else', 'for', 'while', 'do', //
  'switch', 'case', 'break', 'continue', 'try', 'catch', 'finally', 'throw',
  'import', 'export', 'default', 'extends', 'from', 'interface', 'enum',
  'type', 'declare', 'namespace',
};

/// What a member of a class can start with.
const inClass = ['constructor', 'static', 'async', 'get', 'set'];
const typeScriptInClass = [
  ...inClass, 'private', 'public', 'readonly', 'protected', 'abstract', //
  'override', 'declare',
];

const typeScriptWords = [
  'interface', 'type', 'enum', 'implements', 'private', 'public', 'readonly', //
  'protected', 'abstract', 'declare', 'namespace', 'keyof', 'satisfies',
];

const typeScriptTypes = [
  'string', 'number', 'boolean', 'void', 'null', 'undefined', 'any', //
  'unknown', 'never', 'object', 'Array', 'Promise', 'Record', 'Partial',
  'Readonly', 'Pick', 'Omit', 'Map', 'Set', 'Date', 'Error', 'HTMLElement',
  'HTMLInputElement', 'HTMLButtonElement', 'Event',
];

/// By what is before the dot. The empty name is for anything else.
const javaScriptMembers = {
  'console': [
    'log', 'error', 'warn', 'table', 'info', 'clear', 'time', 'timeEnd', //
    'group', 'groupEnd', 'debug', 'dir', 'count', 'assert', 'trace',
  ],
  'document': [
    'querySelector', 'getElementById', 'querySelectorAll', 'createElement', //
    'addEventListener', 'body', 'getElementsByClassName', 'title',
    'getElementsByTagName', 'documentElement', 'head', 'cookie',
    'createTextNode', 'createDocumentFragment', 'activeElement',
    'removeEventListener', 'forms', 'location', 'readyState',
  ],
  'classList': ['add', 'remove', 'toggle', 'contains', 'replace', 'length'],
  'window': [
    'addEventListener', 'location', 'innerWidth', 'innerHeight', 'scrollTo', //
    'localStorage', 'sessionStorage', 'alert', 'confirm', 'prompt', 'open',
    'setTimeout', 'setInterval', 'document', 'scrollY', 'scrollX', 'history',
    'navigator', 'requestAnimationFrame', 'removeEventListener', 'onload',
    'getComputedStyle', 'matchMedia', 'fetch', 'close',
  ],
  'style': [
    'color', 'display', 'backgroundColor', 'width', 'height', 'transform', //
    'opacity', 'left', 'top', 'right', 'bottom', 'border', 'margin', 'padding',
    'fontSize', 'position', 'visibility', 'transition', 'setProperty',
    'background', 'backgroundImage', 'borderRadius', 'fontWeight', 'textAlign',
    'cursor', 'zIndex', 'overflow', 'animation', 'marginTop', 'marginLeft',
  ],
  'Math': [
    'random', 'floor', 'round', 'max', 'min', 'ceil', 'abs', 'sqrt', 'pow', //
    'trunc', 'PI', 'sin', 'cos', 'tan', 'atan2', 'hypot', 'log', 'log10',
    'log2', 'sign', 'cbrt', 'exp', 'E',
  ],
  'Object': [
    'keys', 'entries', 'values', 'assign', 'freeze', 'fromEntries', 'create', //
    'getPrototypeOf', 'defineProperty', 'getOwnPropertyNames', 'is', 'isFrozen',
    'prototype', 'seal', 'hasOwn', 'groupBy',
  ],
  'Array': ['isArray', 'from', 'of'],
  'JSON': ['stringify', 'parse'],
  'Number': [
    'isInteger', 'parseFloat', 'parseInt', 'isNaN', 'isFinite', //
    'MAX_SAFE_INTEGER', 'MIN_SAFE_INTEGER', 'EPSILON', 'MAX_VALUE',
  ],
  'localStorage': [
    'getItem', 'setItem', 'removeItem', 'clear', 'length', 'key', //
  ],
  'Promise': ['all', 'resolve', 'reject', 'race', 'allSettled', 'any'],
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
  '__name__', 'as', 'del', 'match', 'case', 'iter', 'next', 'hasattr',
  'getattr', 'setattr', 'chr', 'ord', 'divmod', 'format', 'bytes', 'object',
  'StopIteration', 'ZeroDivisionError', 'NotImplementedError', 'AttributeError',
  'FileNotFoundError', 'RuntimeError',
];

/// These can't be a value, or a part of one.
const pythonStatements = {
  'def', 'return', 'while', 'class', 'import', 'from', 'try', 'except', //
  'finally', 'raise', 'pass', 'break', 'continue', 'with', 'assert', 'global',
  'nonlocal', 'elif', 'del', 'match', 'case', 'as',
};

const pythonFunctions = {
  'print', 'range', 'len', 'input', 'open', 'enumerate', 'zip', 'sorted', //
  'sum', 'min', 'max', 'abs', 'round', 'map', 'filter', 'reversed', 'any',
  'all', 'isinstance', 'type', 'iter', 'next', 'hasattr', 'getattr', 'setattr',
  'chr', 'ord', 'divmod', 'format',
};
const pythonTypes = {
  'int', 'str', 'float', 'list', 'dict', 'set', 'tuple', 'bool', 'bytes', //
};

/// The members that are not functions. The other ones are.
const pythonProperties = {
  'pi', 'inf', 'e', 'path', 'environ', 'name', 'sep', 'argv', 'stdin', //
  'stdout', 'stderr', 'version', 'modules', 'platform', 'maxsize',
  'executable', 'IGNORECASE', 'MULTILINE', 'DOTALL', 'ascii_letters',
  'digits', 'punctuation', 'ascii_lowercase', 'ascii_uppercase', 'whitespace',
  'printable', 'JSONDecodeError',
};

/// Nothing goes in the brackets of these.
const pythonWithoutValues = {
  'lower', 'upper', 'strip', 'lstrip', 'rstrip', 'isdigit', 'isalpha', //
  'isalnum', 'islower', 'isupper', 'title', 'capitalize', 'keys', 'values',
  'items', 'copy', 'clear', 'close', 'read', 'readline', 'readlines',
  'swapcase', 'reverse', 'sort', 'total_seconds', 'casefold', 'getcwd',
  'perf_counter', 'monotonic', 'random', 'time',
};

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
  'math': [
    'sqrt', 'floor', 'ceil', 'pi', 'pow', 'log', 'sin', 'cos', 'tan', //
    'factorial', 'gcd', 'fabs', 'hypot', 'isclose', 'inf', 'radians', 'degrees',
    'log10', 'log2', 'exp', 'prod', 'comb', 'perm', 'trunc', 'e', 'atan2',
    'isqrt', 'lcm', 'isnan', 'dist',
  ],
  'random': [
    'randint', 'choice', 'shuffle', 'random', 'sample', 'uniform', 'choices', //
    'randrange', 'seed', 'gauss',
  ],
  'json': ['loads', 'dumps', 'load', 'dump', 'JSONDecodeError'],
  'time': [
    'sleep', 'time', 'perf_counter', 'strftime', 'localtime', 'monotonic', //
    'gmtime', 'ctime', 'process_time',
  ],
  'os': [
    'path', 'listdir', 'getcwd', 'environ', 'makedirs', 'mkdir', 'remove', //
    'rename', 'system', 'getenv', 'name', 'sep', 'walk', 'chdir',
  ],
  'sys': [
    'argv', 'exit', 'path', 'stdin', 'stdout', 'stderr', 'version', 'modules', //
    'platform', 'maxsize', 'executable',
  ],
  're': [
    'sub', 'search', 'match', 'findall', 'compile', 'split', 'fullmatch', //
    'finditer', 'escape', 'IGNORECASE', 'MULTILINE', 'DOTALL',
  ],
  'string': [
    'ascii_letters', 'digits', 'punctuation', 'ascii_lowercase', //
    'ascii_uppercase', 'whitespace', 'printable', 'capwords',
  ],
  '': [
    'append', 'join', 'split', 'format', 'items', 'keys', 'values', 'get', //
    'lower', 'upper', 'strip', 'replace', 'pop', 'insert', 'remove', 'extend',
    'sort', 'reverse', 'index', 'count', 'find', 'startswith', 'endswith',
    'isdigit', 'isalpha', 'title', 'capitalize', 'update', 'add', 'copy',
    'clear', 'read', 'write', 'close', 'lstrip', 'rstrip', 'isalnum',
    'islower', 'isupper', 'swapcase', 'center', 'zfill', 'setdefault',
    'readlines', 'readline', 'union', 'intersection', 'difference', 'discard',
    'total_seconds', 'casefold', 'partition', 'encode', 'decode',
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
  'font-style', 'text-shadow', 'text-indent', 'outline', 'content',
  'aspect-ratio', 'overflow-x', 'overflow-y', 'column-gap', 'row-gap',
  'grid-gap', 'place-items', 'flex-grow', 'flex-shrink', 'flex-basis', 'order',
  'animation-name', 'animation-duration', 'animation-iteration-count',
  'animation-timing-function', 'animation-delay', 'animation-fill-mode',
  'animation-direction', 'transform-origin', 'transition-duration',
  'transition-property', 'word-spacing', 'word-wrap', 'pointer-events',
  'user-select', 'object-position', 'font',
];

const _alignments = [
  'center', 'flex-start', 'flex-end', 'stretch', 'start', 'end', //
];
const _distributions = [
  'center', 'space-between', 'space-around', 'space-evenly', //
  'flex-start', 'flex-end', 'stretch', 'start', 'end',
];
const _colors = [
  'black', 'white', 'red', 'green', 'blue', 'yellow', 'orange', 'purple', //
  'gray', 'pink', 'brown', 'transparent', 'lightblue', 'lightgray', 'darkblue',
  'navy', 'teal', 'crimson', 'tomato', 'gold', 'silver', 'coral', 'salmon',
  'whitesmoke',
];
const _sizes = ['fit-content', 'max-content', 'min-content', 'calc'];
const _borderStyles = ['solid', 'dashed', 'dotted', 'none', 'double'];

const cssValues = {
  'color': _colors,
  'background-color': _colors,
  'background': [..._colors, 'linear-gradient'],
  'border': [..._borderStyles, ..._colors],
  'border-color': _colors,
  'border-style': _borderStyles,
  'display': [
    'flex', 'grid', 'block', 'inline-block', 'none', 'inline', //
    'inline-flex', 'inline-grid',
  ],
  'justify-content': _distributions,
  'align-items': _alignments,
  'align-content': _distributions,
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
  'width': ['auto', ..._sizes],
  'height': ['auto', ..._sizes],
  'max-width': _sizes,
  'max-height': _sizes,
  'min-width': ['auto', ..._sizes],
  'min-height': ['auto', ..._sizes],
  'flex-basis': ['auto', ..._sizes],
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

/// What goes before the color of a border or a shadow.
const cssLineStyles = {
  'solid', 'dashed', 'dotted', 'double', 'groove', 'ridge', 'inset', //
  'outset', 'hidden', 'thin', 'medium', 'thick',
};

/// Properties with a number that has no unit.
const cssNumberProperties = {
  'z-index', 'line-height', 'order', 'flex', 'flex-grow', //
  'flex-shrink', 'grid-row', 'grid-column', 'grid-area', 'grid-row-start',
  'grid-row-end', 'grid-column-start', 'grid-column-end', 'aspect-ratio',
  'animation-iteration-count', 'column-count', 'columns', 'tab-size', 'scale',
  'line-clamp', 'zoom', 'orphans', 'widows', 'font-size-adjust',
  'shape-image-threshold',
};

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
  'caption', 'mark', 'small', 'cite', 'picture', 'svg', 'path', 'circle',
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'pre', 'sub', 'sup', 'del', 'ins',
];

const htmlVoidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', //
  'source', 'track', 'wbr',
};

/// Tags that are of no use without attributes.
const htmlTagsWithAttributes = {
  'a', 'circle', 'iframe', 'img', 'input', 'link', 'meta', 'path', 'source', //
  'svg',
};

const htmlTagsInHead = {'title', 'style', 'script', 'template'};

const htmlAttributes = [
  'class', 'href', 'src', 'alt', 'type', 'name', 'value', 'placeholder', //
  'style', 'target', 'title', 'action', 'method', 'width', 'height', 'rel',
  'lang', 'charset', 'content', 'onclick', 'aria-label', 'aria-hidden',
  'role', 'data-', 'colspan', 'rowspan', 'maxlength', 'minlength', 'pattern',
  'required', 'checked', 'disabled', 'readonly', 'selected', 'multiple',
  'autofocus', 'autoplay', 'controls', 'loop', 'muted', 'hidden', 'defer',
  'async', 'id', 'for', 'min', 'max', 'step', 'scope',
];

/// The most likely ones for some tags. The other tags get [htmlAttributes].
const htmlAttributesOf = {
  'textarea': ['rows', 'cols', 'placeholder', 'name', 'required'],
  'video': ['controls', 'src', 'autoplay', 'loop', 'muted', 'poster', 'width'],
  'audio': ['controls', 'src', 'autoplay', 'loop', 'muted'],
  'form': ['action', 'method'],
  'link': ['rel', 'href'],
  'meta': ['charset', 'name', 'content'],
  'script': ['src', 'type', 'defer'],
  'iframe': ['src', 'title', 'width', 'height', 'allowfullscreen'],
};

/// Attributes without a value.
const htmlFlags = {
  'required', 'checked', 'disabled', 'readonly', 'selected', 'multiple', //
  'autofocus', 'autoplay', 'controls', 'loop', 'muted', 'hidden', 'defer',
  'async', 'allowfullscreen',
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
