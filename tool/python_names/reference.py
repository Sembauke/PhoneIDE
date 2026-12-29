"""What each name in a Python file is, worked out with Python's own parser.

This is the answer key for `lib/highlighting/engine/python_names.dart`, which
has to reach the same answers in Dart, without Python. The rules are described
there. Used by test/engine/python_real_files_test.dart:

    python3 reference.py OUTPUT FILE_OR_FOLDER...

writes one line per file: its path, `<offset><kind>` for each name, and
`<start>:<end><kind>` for everything else but spaces, separated by tabs.
Offsets count UTF-16 code units, like Dart's. Kinds of names: f function,
t type, m module, v variable, c constant, k keyword argument, - not known.
Other kinds: # comment, s string (for an f-string, the parts outside its
fields), n number, w keyword, o operator or bracket.
Files that this Python can't parse are listed with `!` and the reason. Instead
of a file or folder, `@LIST` names a file that lists them, one per line.
"""

import ast
import bisect
import io
import keyword
import multiprocessing
import pathlib
import re
import symtable
import sys
import tokenize
import warnings

ROOT = pathlib.Path(__file__).resolve().parents[2]
OTHER_TOKENS = {
    "COMMENT": "#", "NUMBER": "n", "OP": "o", "STRING": "s",
    "FSTRING_START": "s", "FSTRING_MIDDLE": "s", "FSTRING_END": "s",
    "TSTRING_START": "s", "TSTRING_MIDDLE": "s", "TSTRING_END": "s",
}
ENUMS = {"Enum", "IntEnum", "Flag", "IntFlag", "StrEnum"}
FACTORIES = {
    "typing": {"NamedTuple", "TypedDict", "NewType", "TypeVar", "ParamSpec",
               "TypeVarTuple"},
    "collections": {"namedtuple"},
    "enum": ENUMS,
    "dataclasses": {"make_dataclass"},
}


def load_library():
    text = (ROOT / "lib/highlighting/engine/python_library.dart").read_text()
    modules, methods = {}, {}
    for key, value in re.findall(r"^  '(.*?)': '(.*)',$", text, re.M):
        if ":" not in value:
            methods[key] = set(value.split())
            continue
        kinds, what = modules.setdefault(key, {}), None
        for word in value.split():
            if word.endswith(":"):
                what = word[:-1]
            else:
                kinds[word] = what
    return modules, methods


MODULES, METHODS = load_library()
BUILTINS = MODULES.pop("builtins")


class Entity:
    """What a name stands for: `kind`, and what is known about its members."""

    def __init__(self, kind, cls=None, module=None, builtin=None, lib=None):
        self.kind = kind
        self.cls = cls  # a ClassInfo: the class, or for a variable its class
        self.module = module  # dotted path
        self.builtin = builtin
        self.lib = lib  # (module, name)


UNKNOWN = Entity(None)
VARIABLE = Entity("variable")
CONSTANT = Entity("constant")
FUNCTION = Entity("function")
TYPE = Entity("type")


class Binding:
    def __init__(self, what, pos, **extra):
        self.what = what
        self.pos = pos
        self.value = self.annotation = self.cls = self.scope = None
        self.is_property = self.is_none = self.wraps = self.busy = False
        self.module = self.name = None
        self.__dict__.update(extra)


class Scope:
    def __init__(self, kind, parent, node=None):
        self.kind = kind  # module, function, class, comprehension, type
        self.parent = parent
        self.node = node
        self.bindings = {}
        self.outer = {}  # names declared global or nonlocal
        self.stars = []


class ClassInfo:
    def __init__(self, scope, bases, outer):
        self.scope = scope
        self.bases = bases
        self.outer = outer
        self.attributes = {}
        self.pos = 0


def is_caps(name):
    return re.fullmatch(r"[A-Z0-9_]*[A-Z][A-Z0-9_]*", name) is not None


def by_convention(name, called):
    bare = name.lstrip("_")
    if not bare:
        return UNKNOWN
    if bare[0].isupper():
        if called or any(c.islower() for c in bare):
            return TYPE
        return CONSTANT
    return FUNCTION if called else UNKNOWN


def is_property(node):
    for decorator in node.decorator_list:
        name = getattr(decorator, "attr", getattr(decorator, "id", ""))
        if name in ("property", "cached_property", "setter", "getter", "deleter"):
            return True
    return False


class Analyzer:
    def __init__(self, text):
        self.text = text
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            self.tree = ast.parse(text)
        self.lines = text.split("\n")
        self.starts = [0]
        for line in self.lines:
            self.starts.append(self.starts[-1] + len(line) + 1)
        self.ascii = text.isascii()
        self.tokens = []
        self.others = []
        for t in tokenize.generate_tokens(io.StringIO(text).readline):
            start = self.starts[t.start[0] - 1] + t.start[1]
            if t.type == tokenize.NAME:
                self.tokens.append((start, t.string))
            kind = ("w" if t.type == tokenize.NAME and keyword.iskeyword(t.string)
                    else OTHER_TOKENS.get(tokenize.tok_name[t.type]))
            if kind and t.string:
                end = self.starts[t.end[0] - 1] + t.end[1]
                self.others.append((start, end, kind))
        self.offsets = [o for o, _ in self.tokens]
        self.out = {}
        self.references = []
        self.called = set()
        self.imported = set()
        self.scopes = []
        self.nonlocals = []

    # Positions.

    def at(self, line, column):
        if not self.ascii:
            data = self.lines[line - 1].encode()[:column]
            column = len(data.decode())
        return self.starts[line - 1] + column

    def start(self, node):
        return self.at(node.lineno, node.col_offset)

    def end(self, node):
        return self.at(node.end_lineno, node.end_col_offset)

    def names(self, start, end):
        low = bisect.bisect_left(self.offsets, start)
        high = bisect.bisect_left(self.offsets, end)
        return self.tokens[low:high]

    # Collecting scopes, bindings and references.

    def new_scope(self, kind, parent, node=None):
        scope = Scope(kind, parent, node)
        self.scopes.append(scope)
        return scope

    def bind(self, scope, name, binding):
        if scope.outer.get(name) == "global":
            while scope.parent:
                scope = scope.parent
        elif scope.outer.get(name) == "nonlocal":
            # The name may only be bound further down in the outer function.
            self.nonlocals.append((scope.parent, name, binding))
            return
        scope.bindings.setdefault(name, []).append(binding)

    def refer(self, scope, name, pos, called=False):
        if called:
            self.called.add(name)
        self.references.append(("name", scope, name, pos, called))

    def store(self, scope, name, pos, binding):
        self.bind(scope, name, binding)
        self.references.append(("store", scope, name, pos, binding))

    def run(self):
        module = self.new_scope("module", None, self.tree)
        self.body(self.tree.body, module)
        for scope, name, binding in self.nonlocals:
            while scope.parent and (
                    scope.kind != "function" or name not in scope.bindings):
                scope = scope.parent
            scope.bindings.setdefault(name, []).append(binding)
        for what, scope, name, pos, extra in self.references:
            if what == "name":
                entity = self.resolve(scope, name, pos, extra)
            elif what == "store":
                entity = (self.resolve(scope, name, extra.pos)
                          if extra.wraps else self.entity(extra, name))
            elif what == "declared":
                # As seen from the end of the file.
                entity = self.resolve(scope, name, len(self.text))
            elif what == "attribute":
                entity = self.attribute(
                    self.evaluate(scope.value, name), scope.attr, extra)
            else:
                entity = Entity(what)
            self.out[pos] = entity.kind
        return self.out

    def body(self, statements, scope):
        self.declare(statements, scope)
        for statement in statements:
            self.statement(statement, scope)

    def declare(self, statements, scope):
        """Finds global and nonlocal, which apply to their whole scope."""
        stack = list(statements)
        while stack:
            node = stack.pop()
            if isinstance(node, (ast.Global, ast.Nonlocal)):
                word = "global" if isinstance(node, ast.Global) else "nonlocal"
                for name in node.names:
                    scope.outer[name] = word
            elif not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef,
                                       ast.ClassDef, ast.expr)):
                stack.extend(ast.iter_child_nodes(node))

    def statement(self, node, scope):
        method = getattr(self, "on_" + type(node).__name__, None)
        if method:
            method(node, scope)
            return
        for child in ast.iter_child_nodes(node):
            if isinstance(child, ast.expr):
                self.expression(child, scope)
            else:
                self.statement(child, scope)

    def on_FunctionDef(self, node, scope):
        name_at = self.names(self.start(node), self.end(node))
        index = 2 if isinstance(node, ast.AsyncFunctionDef) else 1
        for decorator in node.decorator_list:
            self.expression(decorator, scope, called=True)
        self.store(scope, node.name, name_at[index][0], Binding(
            "def", self.start(node.body[0]), is_property=is_property(node)))
        if node.type_params:
            defaults = scope
            scope = self.type_scope(node, scope)
        else:
            defaults = scope
        function = self.new_scope("function", scope, node)
        static = any(getattr(d, "id", "") == "staticmethod"
                     for d in node.decorator_list)
        owner = defaults.cls if defaults.kind == "class" and not static else None
        self.arguments(node.args, function, scope, defaults, owner)
        if node.returns:
            self.expression(node.returns, scope)
        self.body(node.body, function)

    on_AsyncFunctionDef = on_FunctionDef

    def arguments(self, args, function, annotations, defaults, owner=None):
        positional = args.posonlyargs + args.args
        for arg in [*positional, args.vararg, *args.kwonlyargs, args.kwarg]:
            if arg is None:
                continue
            cls = owner if positional and arg is positional[0] else None
            plain = arg is not args.vararg and arg is not args.kwarg
            self.store(function, arg.arg, self.start(arg), Binding(
                "param", 0, cls=cls, scope=annotations,
                annotation=arg.annotation if plain else None))
            if arg.annotation:
                self.expression(arg.annotation, annotations)
        for default in args.defaults + [d for d in args.kw_defaults if d]:
            self.expression(default, defaults)

    def type_scope(self, node, scope):
        scope = self.new_scope("type", scope, node)
        for param in node.type_params:
            name, *_ = self.names(self.start(param), self.end(param))
            self.store(scope, param.name, name[0], Binding("type", 0))
            for field in ("bound", "default_value"):
                if getattr(param, field, None):
                    self.expression(getattr(param, field), scope)
        return scope

    def on_ClassDef(self, node, scope):
        for decorator in node.decorator_list:
            self.expression(decorator, scope, called=True)
        info = ClassInfo(None, node.bases, scope)
        info.pos = self.start(node)
        name = self.names(self.start(node), self.end(node))[1]
        self.store(scope, node.name, name[0], Binding(
            "class", self.start(node.body[0]), cls=info))
        if node.type_params:
            scope = info.outer = self.type_scope(node, scope)
        for base in node.bases:
            self.expression(base, scope)
        for keyword in node.keywords:
            self.keyword(keyword, scope)
        info.scope = self.new_scope("class", scope, node)
        info.scope.cls = info
        self.body(node.body, info.scope)

    def keyword(self, node, scope):
        if node.arg:
            self.references.append(("keyword", None, None, self.start(node), None))
        self.expression(node.value, scope)

    def on_TypeAlias(self, node, scope):
        self.target(node.name, scope, Binding("type", self.end(node)))
        if node.type_params:
            scope = self.type_scope(node, scope)
        self.expression(node.value, scope)

    def on_Import(self, node, scope):
        for alias in node.names:
            tokens = self.names(self.start(alias), self.end(alias))
            parts = alias.name.split(".")
            for i in range(len(parts)):
                self.imported.add(".".join(parts[:i + 1]))
            path = alias.name if alias.asname else parts[0]
            self.bind(scope, alias.asname or parts[0],
                      Binding("module", self.end(alias), module=path))
            for offset, text in tokens:
                if text != "as":
                    self.references.append(("module", None, None, offset, None))

    def on_ImportFrom(self, node, scope):
        for offset, text in self.names(
                self.start(node) + 4, self.start(node.names[0])):
            if text != "import":
                self.references.append(("module", None, None, offset, None))
        module = None if node.level else node.module
        for alias in node.names:
            if alias.name == "*":
                scope.stars.append(module)
                continue
            binding = Binding("from", self.end(alias), module=module,
                              name=alias.name)
            tokens = self.names(self.start(alias), self.end(alias))
            for offset, _ in tokens[::2]:
                self.references.append(
                    ("store", scope, alias.asname or alias.name, offset, binding))
            self.bind(scope, alias.asname or alias.name, binding)

    def on_Global(self, node, scope):
        for offset, name in self.names(self.start(node), self.end(node))[1:]:
            self.references.append(("declared", scope, name, offset, None))

    on_Nonlocal = on_Global

    def on_Assign(self, node, scope):
        for target in node.targets:
            self.target(target, scope, self.value_binding(
                target, node.value, scope, self.end(node)))
        self.expression(node.value, scope)

    def value_binding(self, target, value, scope, pos):
        root = value
        while isinstance(root, (ast.Call, ast.Attribute, ast.Subscript)):
            root = root.func if isinstance(root, ast.Call) else root.value
        wraps = (isinstance(target, ast.Name) and isinstance(value, ast.Call)
                 and isinstance(root, ast.Name)
                 and any(isinstance(a, ast.Name) and a.id == target.id
                         for a in value.args))
        none = isinstance(value, ast.Constant) and value.value is None
        return Binding("value", pos, value=value, scope=scope,
                       is_none=none, wraps=wraps)

    def on_AnnAssign(self, node, scope):
        if node.value:
            binding = self.value_binding(
                node.target, node.value, scope, self.end(node))
        else:
            binding = Binding("value", self.end(node), scope=scope)
        binding.annotation = node.annotation
        self.target(node.target, scope, binding)
        self.expression(node.annotation, scope)
        if node.value:
            self.expression(node.value, scope)

    def on_AugAssign(self, node, scope):
        self.target(node.target, scope, Binding("variable", self.end(node)))
        self.expression(node.value, scope)

    def target(self, node, scope, binding):
        if isinstance(node, ast.Name):
            self.store(scope, node.id, self.start(node), binding)
        elif isinstance(node, (ast.Tuple, ast.List)):
            for item in node.elts:
                self.target(item, scope, Binding("variable", binding.pos))
        elif isinstance(node, ast.Starred):
            self.target(node.value, scope, Binding("variable", binding.pos))
        else:
            if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name):
                self.attribute_store(node, scope, binding)
            self.expression(node, scope)

    def attribute_store(self, node, scope, binding):
        function = scope
        while function and function.kind == "comprehension":
            function = function.parent
        for candidate in (function.bindings.get(node.value.id, ())
                          if function else ()):
            if candidate.what == "param" and candidate.cls:
                binding.wraps = False
                candidate.cls.attributes.setdefault(node.attr, []).append(binding)

    def on_For(self, node, scope):
        self.target(node.target, scope, Binding("variable", self.end(node.iter)))
        self.expression(node.iter, scope)
        for child in node.body + node.orelse:
            self.statement(child, scope)

    on_AsyncFor = on_For

    def on_withitem(self, node, scope):
        self.expression(node.context_expr, scope)
        if node.optional_vars:
            self.target(node.optional_vars, scope,
                        Binding("variable", self.end(node.optional_vars)))

    def on_ExceptHandler(self, node, scope):
        if node.type:
            self.expression(node.type, scope)
        if node.name:
            after = self.end(node.type)
            offset = next(self.offsets[i + 1]
                          for i in range(bisect.bisect_left(self.offsets, after),
                                         len(self.offsets))
                          if self.tokens[i][1] == "as")
            self.store(scope, node.name, offset, Binding("variable", offset))
        for child in node.body:
            self.statement(child, scope)

    def last_name(self, node, scope):
        offset, name = self.names(self.start(node), self.end(node))[-1]
        self.store(scope, name, offset, Binding("variable", offset))

    def on_MatchAs(self, node, scope):
        if node.pattern:
            self.statement(node.pattern, scope)
        if node.name:
            self.last_name(node, scope)

    def on_MatchStar(self, node, scope):
        if node.name:
            self.last_name(node, scope)

    def on_MatchMapping(self, node, scope):
        for key, pattern in zip(node.keys, node.patterns):
            self.expression(key, scope)
            self.statement(pattern, scope)
        if node.rest:
            self.last_name(node, scope)

    # Expressions.

    def expression(self, node, scope, called=False):
        if isinstance(node, ast.Name):
            self.refer(scope, node.id, self.start(node), called)
        elif isinstance(node, ast.Attribute):
            self.expression(node.value, scope)
            self.references.append((
                "attribute", node, scope, self.names(
                    self.end(node.value), self.end(node))[-1][0], called))
        elif isinstance(node, ast.Call):
            self.expression(node.func, scope, called=True)
            for arg in node.args:
                self.expression(arg, scope)
            for keyword in node.keywords:
                self.keyword(keyword, scope)
        elif isinstance(node, ast.Lambda):
            function = self.new_scope("function", scope, node)
            self.arguments(node.args, function, scope, scope)
            self.expression(node.body, function)
        elif isinstance(node, ast.NamedExpr):
            holder = scope
            while holder.kind == "comprehension":
                holder = holder.parent
            self.store(holder, node.target.id, self.start(node.target), Binding(
                "variable", self.end(node.target)))
            self.expression(node.value, scope)
        elif isinstance(node, (ast.ListComp, ast.SetComp, ast.GeneratorExp,
                               ast.DictComp)):
            inner = self.new_scope("comprehension", scope, node)
            for i, generator in enumerate(node.generators):
                self.target(generator.target, inner, Binding("variable", 0))
                self.expression(generator.iter, inner if i else scope)
                for test in generator.ifs:
                    self.expression(test, inner)
            for field in ("elt", "key", "value"):
                if getattr(node, field, None):
                    self.expression(getattr(node, field), inner)
        else:
            for child in ast.iter_child_nodes(node):
                if isinstance(child, ast.expr):
                    self.expression(child, scope)

    # Resolving.

    def pick(self, scope, name, pos, immediate):
        """The binding of name in this scope that a use at pos sees."""
        candidates = scope.bindings.get(name, [])
        for skip in ("is_none", "wraps"):
            kept = [b for b in candidates if not getattr(b, skip)]
            candidates = kept or candidates
        if not candidates:
            return None, False
        candidates = sorted(candidates, key=lambda b: b.pos)
        if not immediate:
            return candidates[-1], True
        before = [b for b in candidates if b.pos <= pos]
        if before:
            return before[-1], True
        return candidates[0], scope.kind not in ("class", "module")

    def resolve(self, scope, name, pos, called=False):
        immediate = own = True
        fallback = None
        while scope:
            word = scope.outer.get(name)
            if word == "global":
                while scope.parent:
                    immediate = immediate and scope.kind != "function"
                    scope = scope.parent
            if scope.kind != "class" or own:
                binding, sure = self.pick(scope, name, pos, immediate)
                if binding and sure:
                    return self.entity(binding, name)
                fallback = fallback or binding
            for module in scope.stars:
                kind = MODULES.get(module, {}).get(name)
                if kind:
                    return self.from_library(module, name)
            immediate = immediate and scope.kind != "function"
            own = own and scope.kind == "type"
            scope = scope.parent
        kind = BUILTINS.get(name)
        if kind in ("function", "type"):
            return Entity(kind, builtin=name)
        return self.entity(fallback, name) if fallback else UNKNOWN

    def from_library(self, module, name):
        path = f"{module}.{name}"
        kind = MODULES[module][name]
        if kind == "module":
            return Entity("module", module=path)
        if kind == "variable" and is_caps(name):
            return CONSTANT
        return Entity(kind, lib=(module, name))

    def entity(self, binding, name):
        if binding.busy:
            return VARIABLE
        binding.busy = True
        try:
            return self.entity_of(binding, name)
        finally:
            binding.busy = False

    def entity_of(self, binding, name):
        what = binding.what
        if what == "def":
            return FUNCTION
        if what == "class":
            return Entity("type", cls=binding.cls)
        if what == "type":
            return TYPE
        if what == "module":
            return Entity("module", module=binding.module)
        if what == "from":
            if binding.name in MODULES.get(binding.module, {}):
                return self.from_library(binding.module, binding.name)
            path = f"{binding.module}.{binding.name}"
            if binding.module and (path in MODULES or path in self.imported):
                return Entity("module", module=path)
            return by_convention(binding.name, name in self.called)
        if what == "param":
            cls = binding.cls or self.annotated(binding)
            return Entity("variable", cls=cls)
        entity = VARIABLE
        if what == "value":
            if self.is_alias(binding):
                return TYPE
            if binding.value is not None:
                entity = self.assigned(binding.value, binding.scope)
            if entity.kind == "variable" and binding.annotation is not None:
                entity = Entity("variable", cls=self.annotated(binding))
        if entity.kind == "variable" and is_caps(name):
            return Entity("constant", cls=entity.cls)
        return entity

    def is_alias(self, binding):
        node = binding.annotation
        return getattr(node, "id", getattr(node, "attr", "")) == "TypeAlias"

    def annotated(self, binding):
        if isinstance(binding.annotation, (ast.Name, ast.Attribute)):
            entity = self.evaluate(binding.annotation, binding.scope)
            if entity.kind == "type":
                return entity.cls
        return None

    def assigned(self, value, scope):
        """What `name = value` makes of name."""
        if isinstance(value, ast.Lambda):
            return FUNCTION
        if isinstance(value, (ast.Name, ast.Attribute)):
            entity = self.evaluate(value, scope)
            if entity.kind in ("function", "type", "module"):
                return entity
            return Entity("variable", cls=entity.cls)
        if isinstance(value, ast.Call):
            entity = self.evaluate(value.func, scope)
            if entity.lib and entity.lib[1] in FACTORIES.get(entity.lib[0], ()):
                return TYPE
            if entity.builtin == "type" and len(value.args) == 3:
                return TYPE
            if entity.kind == "type":
                return Entity("variable", cls=entity.cls)
        if self.is_type(value, scope):
            return TYPE
        return VARIABLE

    def is_type(self, value, scope):
        """Whether value is a type written as an expression (`list[int]`)."""
        if isinstance(value, ast.Subscript):
            entity = self.evaluate(value.value, scope)
            return (entity.kind == "type"
                    and (entity.builtin or entity.lib) is not None)
        if isinstance(value, ast.BinOp) and isinstance(value.op, ast.BitOr):
            return all(self.is_type_or_none(v, scope)
                       for v in (value.left, value.right))
        return False

    def is_type_or_none(self, value, scope):
        if isinstance(value, (ast.Name, ast.Attribute)):
            return self.evaluate(value, scope).kind == "type"
        if isinstance(value, ast.Constant):
            return value.value is None
        return self.is_type(value, scope)

    def evaluate(self, node, scope):
        if isinstance(node, ast.Name):
            return self.resolve(scope, node.id, self.start(node))
        if isinstance(node, ast.Attribute):
            return self.attribute(self.evaluate(node.value, scope), node.attr, False)
        return UNKNOWN

    def attribute(self, base, name, called):
        if base.kind == "module":
            path = f"{base.module}.{name}"
            if name in MODULES.get(base.module, {}):
                return self.from_library(base.module, name)
            if path in self.imported or path in MODULES:
                return Entity("module", module=path)
            entity = by_convention(name, called)
            return VARIABLE if entity is UNKNOWN else entity
        if base.cls:
            entity = self.member(base.cls, name, set())
            if entity:
                return entity
        if name in METHODS.get(base.builtin, ()) and base.kind == "type":
            return FUNCTION
        if called:
            return FUNCTION
        return CONSTANT if is_caps(name) else VARIABLE

    def member(self, cls, name, seen):
        if cls in seen:
            return None
        seen.add(cls)
        binding, _ = self.pick(cls.scope, name, 0, False)
        if binding:
            if binding.is_property:
                return VARIABLE
            if (binding.what == "value" and not name.startswith("_")
                    and self.is_enum(cls, set())):
                return CONSTANT
            return self.entity(binding, name)
        attributes = cls.attributes.get(name)
        if attributes:
            kept = [b for b in attributes if not b.is_none] or attributes
            return self.entity(kept[-1], name)
        for base in cls.bases:
            entity = self.evaluate(base, cls.outer)
            if entity.kind == "type" and entity.cls:
                found = self.member(entity.cls, name, seen)
                if found:
                    return found
        return None

    def is_enum(self, cls, seen):
        if cls in seen:
            return False
        seen.add(cls)
        for base in cls.bases:
            entity = self.evaluate(base, cls.outer)
            if entity.lib and entity.lib[0] == "enum" and entity.lib[1] in ENUMS:
                return True
            if entity.kind == "type" and entity.cls and self.is_enum(entity.cls, seen):
                return True
        return False

    # Checking this script itself.

    def check(self):
        """Compares the scopes with Python's own symbol table, and makes sure
        that every name in the file got an answer. Returns complaints."""
        complaints = []
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            table = symtable.symtable(self.text, "f", "exec")
        theirs = {}
        stack = [table]
        while stack:
            t = stack.pop()
            stack.extend(t.get_children())
            kind = str(getattr(t.get_type(), "value", t.get_type()))
            if kind not in ("module", "function", "class"):
                continue
            if t.get_name() in ("listcomp", "setcomp", "dictcomp", "genexpr"):
                kind = "comprehension"
            names = frozenset(
                s.get_name() for s in t.get_symbols()
                if (s.is_local() and (s.is_assigned() or s.is_imported()
                                      or s.is_annotated()) or s.is_parameter())
                and not s.get_name().startswith((".", "__class")))
            theirs.setdefault((kind, t.get_lineno()), []).append(names)
        # Python folds comprehensions into the function around them.
        folded = {name for scope in self.scopes
                  if scope.kind == "comprehension" for name in scope.bindings}
        for scope in self.scopes:
            if scope.kind == "type":
                continue
            line = getattr(scope.node, "lineno", 0)
            mine = set(scope.bindings)
            if scope.kind == "module" or any(n.startswith("__") for n in mine):
                continue  # `global` names, and private names get mangled
            found = theirs.get((scope.kind, line), [])
            if scope.kind == "comprehension" and not found:
                continue
            if not any(mine <= f and f - mine <= folded for f in found):
                complaints.append(f"line {line}: {scope.kind} {sorted(mine)} "
                                  f"but Python has {[sorted(f) for f in found]}")
        for i, (offset, text) in enumerate(self.tokens):
            if offset not in self.out and not keyword.iskeyword(text):
                rest = self.text[offset + len(text):].lstrip()
                if (text not in ("match", "case", "type", "_")
                        and rest[:1] != "=" and self.text[offset - 1] != "!"):
                    complaints.append(f"no answer for {text!r} at {offset}")
        return complaints


LETTERS = {"function": "f", "type": "t", "module": "m", "variable": "v",
           "constant": "c", "keyword": "k", None: "-"}


def answer(path, check=False):
    try:
        text = pathlib.Path(path).read_bytes().decode()
    except (OSError, UnicodeDecodeError):
        return path, "! not UTF-8", []
    if text.startswith("\ufeff") or "\r" in text or "\0" in text:
        return path, "! unusual line ends", []
    sys.setrecursionlimit(5000)
    try:
        analyzer = Analyzer(text)
        out = analyzer.run()
        complaints = analyzer.check() if check else []
    except (SyntaxError, RecursionError) as error:
        return path, f"! {type(error).__name__}", []
    wide = [i for i, c in enumerate(text) if ord(c) > 0xFFFF]

    def utf16(offset):
        return offset + bisect.bisect_left(wide, offset)

    names = " ".join(
        f"{utf16(o)}{LETTERS[k]}" for o, k in sorted(out.items()))
    others = " ".join(
        f"{utf16(a)}:{utf16(b)}{k}" for a, b, k in analyzer.others)
    return path, f"{names}\t{others}", complaints


def checked(path):
    return answer(path, check=True)


def main():
    check = "--check" in sys.argv
    output, *roots = [a for a in sys.argv[1:] if a != "--check"]
    files = []
    for root in [*roots]:
        if root.startswith("@"):
            roots.remove(root)
            files += pathlib.Path(root[1:]).read_text().splitlines()
    for root in map(pathlib.Path, roots):
        files += sorted(root.rglob("*.py")) if root.is_dir() else [root]
    wrong = 0
    with multiprocessing.Pool() as pool, open(output, "w") as out:
        for path, line, complaints in pool.imap(
                checked if check else answer, map(str, files), chunksize=8):
            out.write(f"{path}\t{line}\n")
            wrong += len(complaints)
            for complaint in complaints[:3]:
                print(path, complaint)
    print(f"{len(files)} files, {wrong} complaints")


if __name__ == "__main__":
    main()
