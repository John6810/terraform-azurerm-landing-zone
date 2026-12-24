#!/usr/bin/env python3
"""Apply and verify two grammar fixes in the isolated Checkov 3.4.3 environment.

bc-python-hcl2 0.4.3 reserves for/if/in even as attribute names, and cannot
consume multiple comment/newline tokens after an object comprehension intro.
This changes scanner parsing only; no Terraform source or accepted finding is
rewritten. Refuse unreviewed parser versions and preserve the original grammar
alongside the patched file so the compatibility test can compare both parsers.
"""
import argparse
from importlib import metadata, resources
from pathlib import Path
import subprocess


def patch_grammar(grammar):
    identifier = "identifier : /[a-zA-Z_][a-zA-Z0-9_-]*/"
    comprehension = 'for_intro expression "=>"'
    if grammar.count(identifier) != 1 or grammar.count(comprehension) != 1:
        raise ValueError("Unexpected upstream HCL grammar; review compatibility before upgrading")
    grammar = grammar.replace(identifier, identifier + ' | FOR | IF | IN\nFOR: "for"\nIF: "if"\nIN: "in"')
    return grammar.replace(comprehension, 'for_intro _NEW_LINE_OR_COMMENT* expression "=>"')


def verify(original, patched, root):
    import hcl2
    import hcl2.parser as parser
    from lark import Lark
    old = Lark(grammar=original, parser="lalr", propagate_positions=True)
    new = Lark(grammar=patched, parser="lalr", propagate_positions=True)
    files = subprocess.check_output(["git", "ls-files", "-z", "modules"], cwd=root).decode().split("\0")
    unchanged, repaired = 0, []
    for relative in files:
        if not relative.endswith((".tf", ".tftest.hcl")):
            continue
        text = (root / relative).read_text(encoding="utf-8")
        parser.Hcl2.lark_parser = old
        try:
            previous = hcl2.loads(text)
        except Exception:
            previous = None
        parser.Hcl2.lark_parser = new
        current = hcl2.loads(text)  # Every tracked Terraform source/test must parse.
        if previous is not None:
            if current != previous:
                raise ValueError(f"Parser compatibility changed an existing interpretation: {relative}")
            unchanged += 1
        else:
            repaired.append(relative)
    for invalid in ('resource "x" "y" { value = }', 'resource "x" "y" { for = }'):
        try:
            hcl2.loads(invalid)
        except Exception:
            continue
        raise ValueError("Parser unexpectedly accepted invalid HCL")
    print(f"Parser compatibility: {unchanged} unchanged files; {len(repaired)} repaired files")
    for path in repaired:
        print(f"Repaired parsing: {path}")


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--verify", action="store_true")
    options = args.parse_args()
    if metadata.version("checkov") != "3.4.3" or metadata.version("bc-python-hcl2") != "0.4.3":
        raise ValueError("Compatibility fix is reviewed only for Checkov 3.4.3 / bc-python-hcl2 0.4.3")
    path = Path(str(resources.files("hcl2") / "hcl2.lark"))
    backup = path.with_suffix(".lark.original")
    original = backup.read_text(encoding="utf-8") if backup.exists() else path.read_text(encoding="utf-8")
    patched = patch_grammar(original)
    current = path.read_text(encoding="utf-8")
    if current not in (original, patched):
        raise ValueError("Installed grammar was modified independently")
    if options.verify:
        verify(original, patched, Path(__file__).resolve().parents[1])
    if not backup.exists():
        backup.write_text(original, encoding="utf-8")
    path.write_text(patched, encoding="utf-8")
    print("Checkov parser compatibility applied")


if __name__ == "__main__":
    main()
