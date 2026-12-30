"""Writes lib/highlighting/engine/names/python_library.dart: what kind of thing each
public name in Python's standard library is, so that `from random import
Random` can be colored as a class without running any Python.

    python3 tool/python_names/generate_library.py TYPESHED

TYPESHED is a copy of https://github.com/python/typeshed, which describes the
library for type checkers. VS Code's Python extension colors names by it too,
so what looks odd here (`random.randint` is a variable, because typeshed has
`randint = _inst.randint`) looks the same there.
"""

import ast
import pathlib
import re
import sys

VERSION = (3, 14)

# Built-in types whose methods are known (`str.lower`).
TYPES = ["bool", "bytearray", "bytes", "complex", "dict", "float", "frozenset",
         "int", "list", "object", "range", "set", "str", "tuple"]


class Library:
    def __init__(self, root):
        self.root = root
        self.modules = {}
        self.paths = {}
        for path in sorted(root.rglob("*.pyi")):
            parts = path.relative_to(root).with_suffix("").parts
            if parts[-1] == "__init__":
                parts = parts[:-1]
            self.paths[".".join(parts)] = path

    def __getitem__(self, name):
        if name not in self.modules:
            self.modules[name] = module = Module(self, name)
            module.read(ast.parse(self.paths[name].read_text()).body)
        return self.modules[name]


class Module:
    """`names` has everything that a module defines, also what is private.

    Kinds: function, type, constant, variable, module, and alias for
    `error = OSError`: a type when imported by name, a variable as a member.
    """

    def __init__(self, library, name):
        self.library = library
        self.name = name
        self.is_package = library.paths[name].name == "__init__.pyi"
        self.names = {}
        self.exported = set()
        self.listed = set()

    def add(self, name, kind, exported=None):
        # Other systems can have something else by the same name.
        if self.names.get(name, "variable") == "variable":
            self.names[name] = kind
        if exported or exported is None and not name.startswith("_"):
            self.exported.add(name)

    def test(self, node):
        """Whether a condition holds. None if that depends on the system."""
        if isinstance(node, ast.BoolOp):
            values = [self.test(value) for value in node.values]
            decisive = isinstance(node.op, ast.Or)
            if decisive in values:
                return decisive
            return None if None in values else not decisive
        text = ast.unparse(node)
        if text == "TYPE_CHECKING":
            return True
        if "platform" in text or not isinstance(node, ast.Compare):
            return None
        limit = ast.literal_eval(node.comparators[0])
        return VERSION >= limit if isinstance(node.ops[0], ast.GtE) else VERSION < limit

    def kind_of(self, node):
        """What `name = node` refers to."""
        if isinstance(node, ast.Name):
            if node.id not in self.names and self.name != "builtins":
                return self.library["builtins"].names.get(node.id)
            return self.names.get(node.id)
        if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name):
            path = node.value.id
            if self.names.get(path) == "module" and path in self.library.paths:
                return self.library[path].names.get(node.attr)
        # typing.List
        if isinstance(node, ast.Call) and ast.unparse(node.func) == "_Alias":
            return "type"
        return None

    def read(self, body):
        for node in body:
            getattr(self, f"on_{type(node).__name__}", lambda node: None)(node)

    def on_If(self, node):
        holds = self.test(node.test)
        if holds is not False:
            self.read(node.body)
        if holds is not True:
            self.read(node.orelse)

    def on_FunctionDef(self, node):
        self.add(node.name, "function")

    on_AsyncFunctionDef = on_FunctionDef

    def on_ClassDef(self, node):
        only_here = any(
            ast.unparse(d) == "type_check_only" for d in node.decorator_list)
        self.add(node.name, "type", False if only_here else None)

    def on_AnnAssign(self, node):
        if not isinstance(node.target, ast.Name):
            return
        what = ast.unparse(node.annotation).split("[")[0].split(".")[-1]
        self.add(node.target.id, {
            "Final": "constant", "TypeAlias": "type", "_SpecialForm": "type",
            "type": "type",
        }.get(what, "variable"))

    def on_Assign(self, node):
        for target in node.targets:
            if not isinstance(target, ast.Name):
                continue
            if target.id == "__all__":
                self.list(node.value)
            elif self.kind_of(node.value) in ("type", "alias"):
                self.add(target.id, "alias")
            else:
                self.add(target.id, "variable")

    def on_AugAssign(self, node):
        if ast.unparse(node.target) == "__all__":
            self.list(node.value)

    def list(self, node):
        if isinstance(node, (ast.List, ast.Tuple)):
            self.listed.update(item.value for item in node.elts)

    def on_Import(self, node):
        for alias in node.names:
            name = alias.asname or alias.name.split(".")[0]
            self.add(name, "module", alias.asname == alias.name)

    def on_ImportFrom(self, node):
        path = node.module or ""
        if node.level:
            parts = self.name.split(".")
            parts = parts[:len(parts) - node.level + self.is_package]
            path = ".".join([*parts, *filter(None, [path])])
        known = path in self.library.paths
        for alias in node.names:
            if alias.name == "*":
                other = self.library[path]
                for name in other.public():
                    self.add(name, other.names[name], True)
                continue
            kind = self.library[path].names.get(alias.name) if known else None
            if f"{path}.{alias.name}" in self.library.paths:
                kind = "module"
            self.add(alias.asname or alias.name, kind or "variable",
                     alias.asname == alias.name)

    def public(self):
        return sorted(name for name in self.exported | self.listed
                      if name in self.names and not name.startswith("_"))


def is_caps(name):
    return re.fullmatch(r"[A-Z0-9_]*[A-Z][A-Z0-9_]*", name) is not None


def describe(library, name):
    """`<kind>: <name> <name> ...` for a module."""
    groups = {}
    module = library[name]
    for item in module.public():
        kind = module.names[item]
        if kind == "module" and f"{name}.{item}" in library.paths:
            continue
        # Capitals already say so.
        if kind == "constant" and is_caps(item):
            kind = "variable"
        groups.setdefault(kind, []).append(item)
    return " ".join(
        f"{kind}: {' '.join(groups[kind])}" for kind in sorted(groups))


def methods(library, name):
    tree = ast.parse(library.paths["builtins"].read_text())
    found = set()
    for node in tree.body:
        if isinstance(node, ast.ClassDef) and node.name == name:
            for item in node.body:
                if isinstance(item, ast.FunctionDef) and not any(
                        ast.unparse(d) == "property" for d in item.decorator_list):
                    found.add(item.name)
    return sorted(item for item in found if not item.startswith("_"))


def present(root):
    """The modules that this version of Python still has."""
    result = set()
    for line in (root / "VERSIONS").read_text().splitlines():
        found = re.match(r"([\w.]+): 3\.(\d+)-(?:3\.(\d+))?", line)
        if found and not (found[3] and int(found[3]) < VERSION[1]):
            result.add(found[1])
    return result


def main():
    root = pathlib.Path(sys.argv[1]) / "stdlib"
    library = Library(root)
    alive = present(root)
    gone = {line.split(":")[0] for line in (root / "VERSIONS").read_text().splitlines()
            if re.match(r"[\w.]+:", line)} - alive
    for path in list(library.paths):
        parents = {path[:i] for i, c in enumerate(path + ".") if c == "."}
        if parents & gone:
            del library.paths[path]
    names = [path for path in library.paths
             if path == "__future__" or not re.search(r"(^|\.)_", path)]
    target = (pathlib.Path(__file__).resolve().parents[2]
              / "lib/highlighting/engine/names/python_library.dart")
    out = [
        "// Generated by tool/python_names/generate_library.py from typeshed; don't",
        "// edit by hand. See assets/grammars/ATTRIBUTION.md.",
        "library;",
        "",
        "/// The public names of each module: `<kind>: <name> <name> ...`.",
        "const Map<String, String> pythonModules = {",
        *(f"  '{path}': '{listing}'," for path in sorted(names)
          if (listing := describe(library, path))),
        "};",
        "",
        "/// The methods of the built-in types.",
        "const Map<String, String> pythonBuiltinMethods = {",
        *(f"  '{name}': '{' '.join(found)}',"
          for name in TYPES if (found := methods(library, name))),
        "};",
        "",
    ]
    target.write_text("\n".join(out))
    print(target, target.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
