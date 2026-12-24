#!/usr/bin/env python3
"""Select changed Terraform modules and their transitive local consumers."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

import hcl2
from hcl2.utils import SerializationOptions
from lark.exceptions import LarkError

ROOT = Path(__file__).resolve().parents[1]
WAF_GATE = {"ApplicationGatewayManaged", "WafStack", "ApplicationGateway", "KeyVaultStack"}
HCL_OPTIONS = SerializationOptions(strip_string_quotes=True, with_comments=False, explicit_blocks=False)


def catalogue(root):
    return {p.name for p in (root / "modules").iterdir()
            if p.is_dir() and any(p.glob("*.tf"))}


def consumers(root, modules):
    reverse = {}
    for name in sorted(modules):
        for path in sorted((root / "modules" / name).glob("*.tf")):
            with path.open(encoding="utf-8") as stream:
                config = hcl2.load(stream, serialization_options=HCL_OPTIONS)
            for block in config.get("module", []):
                for call in block.values():
                    source = call.get("source", "")
                    if not source.startswith(("./", "../")):
                        continue
                    target = (path.parent / source).resolve()
                    try:
                        parts = target.relative_to(root.resolve() / "modules").parts
                    except ValueError:
                        raise ValueError(f"Local source outside modules/: {path}: {source}")
                    if parts:
                        # Retain missing dependencies so deleting a primitive
                        # still validates any callers remaining in the tree.
                        reverse.setdefault(parts[0], set()).add(name)
    return reverse


def select(root, changed=None):
    modules = catalogue(root)
    if changed is None or any(p.startswith(("pipelines/", "scripts/"))
                              or ("/" not in p and p.endswith(".tf")) for p in changed):
        return sorted(modules)
    selected = {p.split("/")[1] for p in changed
                if p.startswith("modules/") and len(p.split("/")) >= 3}
    if not selected:
        return []
    try:
        reverse = consumers(root, modules)
    except (LarkError, ValueError, OSError):
        # An unsupported/invalid expression must never hide affected callers.
        # The full Terraform checks will provide the authoritative diagnostic.
        print("##vso[task.logissue type=warning]Dependency analysis unavailable; selecting all modules.")
        return sorted(modules)
    pending = list(selected)
    while pending:
        name = pending.pop()
        neighbours = reverse.get(name, set())
        if name in {"ApplicationGatewayManaged", "WafStack"}:
            neighbours = neighbours | WAF_GATE
        for caller in neighbours - selected:
            selected.add(caller)
            pending.append(caller)
    return sorted(selected & modules)


def matrix_for(names):
    matrix = {}
    for name in names:
        key = name
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,99}", key):
            stem = re.sub(r"[^A-Za-z0-9_]", "_", name)[:70]
            key = f"module_{stem}_{hashlib.sha256(name.encode()).hexdigest()[:12]}"
        if key in matrix:
            raise ValueError(f"Duplicate matrix key for module {name}")
        matrix[key] = {"MODULE": name}
    return matrix


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="Fetched target revision; omitted for a full sweep")
    args = parser.parse_args()
    changed = None
    if args.base:
        output = subprocess.check_output(
            ["git", "diff", "--name-only", "--no-renames", "-z", f"{args.base}...HEAD"], cwd=ROOT)
        changed = output.decode("utf-8").rstrip("\0").split("\0") if output else []
    elif os.environ.get("BUILD_REASON") == "PullRequest":
        parser.error("PR selection requires an explicitly fetched --base")
    names = select(ROOT, changed)
    matrix = matrix_for(names)
    print(f"##vso[task.setvariable variable=matrix;isOutput=true]{json.dumps(matrix, separators=(',', ':'))}")
    print(f"##vso[task.setvariable variable=hasModules;isOutput=true]{str(bool(names)).lower()}")
    print(f"Selected {len(names)} modules: {', '.join(names)}")


if __name__ == "__main__":
    main()
