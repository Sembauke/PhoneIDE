#!/usr/bin/env python3
"""Converts a TextMate grammar from Apple property-list XML (.plist /
.tmLanguage) into the plain JSON form phone_ide's highlighting engine loads.

This is a structural format conversion only: plist dict/array/string/data
nodes become JSON objects/arrays/strings, in the same order and with the
same keys, so the grammar's rules and their ordering are unchanged. See
sources.json for where each input file came from and its license.

Usage:
    python3 convert_plist_to_json.py <input.plist> <output.json>
"""
from __future__ import annotations

import json
import plistlib
import sys


def convert(input_path: str, output_path: str) -> None:
    with open(input_path, "rb") as plist_file:
        grammar = plistlib.load(plist_file, dict_type=dict)

    with open(output_path, "w", encoding="utf-8") as json_file:
        json.dump(grammar, json_file, ensure_ascii=False, indent=2, sort_keys=False)
        json_file.write("\n")


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1
    convert(argv[1], argv[2])
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
