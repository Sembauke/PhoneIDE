"""Writes lib/highlighting/engine/python_library.dart: what kind of thing each
public name in Python's standard library is, so that `from random import
randint` can be colored as a function without running any Python.

    python3 tool/python_names/generate_library.py

Adds to what the file already lists, so names can be gathered from several
Python versions: run it with each, the newest last. A module that this Python
doesn't have (Debian and Ubuntu package tkinter separately) keeps what an
earlier run found. Delete the file first to start over.
"""

import builtins
import importlib
import inspect
import pathlib
import re
import types
import warnings

MODULES = """
abc argparse array ast asyncio base64 bisect calendar cmath codecs collections
collections.abc colorsys concurrent concurrent.futures configparser contextlib
copy csv ctypes dataclasses datetime decimal difflib dis doctest email
email.message enum errno fileinput fnmatch fractions functools gc getpass glob
graphlib gzip hashlib heapq hmac html html.parser http http.client http.server
importlib inspect io ipaddress itertools json keyword linecache locale logging
logging.handlers math mimetypes multiprocessing numbers operator os os.path
pathlib pickle platform pprint queue random re secrets select shelve shlex
shutil signal smtplib socket sqlite3 ssl stat statistics string struct
subprocess sys sysconfig tempfile textwrap threading time timeit tkinter
tkinter.colorchooser tkinter.constants tkinter.dnd tkinter.filedialog
tkinter.font tkinter.messagebox tkinter.scrolledtext tkinter.simpledialog
tkinter.ttk token tokenize traceback turtle types typing unicodedata unittest
unittest.mock urllib urllib.error urllib.parse urllib.request uuid warnings
weakref webbrowser xml xml.dom xml.dom.minidom xml.etree xml.etree.ElementTree
xml.sax zipfile zlib zoneinfo
""".split()

# Built-in types whose methods are known (`str.lower`).
TYPES = [bool, bytearray, bytes, complex, dict, float, frozenset, int, list,
         object, range, set, str, tuple]


def kind(value):
    if isinstance(value, types.ModuleType):
        return "module"
    if inspect.isclass(value):
        return "type"
    # Special forms such as typing.List and typing.Optional stand for types.
    if type(value).__module__ == "typing" and not inspect.isroutine(value):
        return "type"
    # Functions in some versions, but used as base classes.
    if getattr(value, "__name__", "") in ("NamedTuple", "TypedDict"):
        return "type"
    if callable(value):
        return "function"
    return "variable"


def names(value):
    listed = getattr(value, "__all__", None)
    if listed is not None:
        return listed
    owner = value.__name__
    return [
        name for name, member in vars(value).items()
        if not name.startswith("_")
        # What a module without __all__ merely imports isn't its own.
        and (not isinstance(member, types.ModuleType)
             or member.__name__.startswith(owner + ".")
             or f"{owner}.{name}" in MODULES)
        and type(member).__name__ != "_Feature"
    ]


def group(kinds):
    result = {}
    for name, what in kinds.items():
        result.setdefault(what, set()).add(name)
    return " ".join(
        f"{what}: {' '.join(sorted(result[what]))}" for what in sorted(result))


def known(path):
    """What earlier runs found: {module: {name: kind}}, {type: {method}}."""
    modules, methods = {}, {}
    if path.exists():
        for key, value in re.findall(r"^  '(.*?)': '(.*)',$", path.read_text(), re.M):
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


def main():
    warnings.simplefilter("ignore")
    root = pathlib.Path(__file__).resolve().parents[2]
    target = root / "lib/highlighting/engine/python_library.dart"
    modules, methods = known(target)
    for path in MODULES:
        try:
            module = importlib.import_module(path)
        except ImportError as error:
            print(f"kept as it was: {path} ({error})")
            continue
        found = modules.setdefault(path, {})
        for name in names(module):
            if hasattr(module, name):
                found[name] = kind(getattr(module, name))
        for other in MODULES:
            parent, _, name = other.rpartition(".")
            if parent == path:
                found[name] = "module"
    modules.setdefault("builtins", {}).update(
        (name, kind(getattr(builtins, name)))
        for name in dir(builtins)
        if not name.startswith("_") and name not in ("True", "False", "None"))
    for value in TYPES:
        methods.setdefault(value.__name__, set()).update(
            name for name in dir(value)
            if not name.startswith("_") and callable(getattr(value, name)))

    out = [
        "// Generated by tool/python_names/generate_library.py; don't edit by hand.",
        "library;",
        "",
        "/// The public names of each module: `<kind>: <name> <name> ...`.",
        "const Map<String, String> pythonModules = {",
        *(f"  '{path}': '{group(modules[path])}'," for path in sorted(modules)),
        "};",
        "",
        "/// The methods of the built-in types.",
        "const Map<String, String> pythonBuiltinMethods = {",
        *(f"  '{name}': '{' '.join(sorted(methods[name]))}',"
          for name in sorted(methods)),
        "};",
        "",
    ]
    target.write_text("\n".join(out))
    print(target, target.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
