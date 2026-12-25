#!/usr/bin/env python3
"""Regenerates android/app/src/main/res/raw/public_suffix_list.txt from the published list.

Usage: tool/update_public_suffix_list.py <public_suffix_list.dat>

Download the input from https://publicsuffix.org/list/public_suffix_list.dat.
The output keeps the licence notice, the version and the rules (ICANN and
private sections). Rules are written the way browsers report hosts: lower
case, punycode for international names.
"""
import pathlib
import sys

source = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
target = pathlib.Path(__file__).parent.parent / "android/app/src/main/res/raw/public_suffix_list.txt"


def ascii_rule(rule: str) -> str:
    mark = rule[0] if rule[0] in "!*" else ""
    body = rule[len(mark):]
    labels = [label.encode("idna").decode("ascii") if label else "" for label in body.lower().split(".")]
    return mark + ".".join(labels)


notice = source[:3]
version = [line for line in source if line.startswith(("// VERSION:", "// COMMIT:"))]
rules = [line.split()[0] for line in source if line.strip() and not line.startswith("//")]
target.parent.mkdir(parents=True, exist_ok=True)
target.write_text("\n".join([*notice, *version, *map(ascii_rule, rules)]) + "\n", encoding="ascii")
print(f"{len(rules)} rules")
