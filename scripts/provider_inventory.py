#!/usr/bin/env python3
"""Report provider requirements declared by the Terraform module catalogue."""
import argparse
import json
import re
import subprocess
import sys
from urllib.request import urlopen

import hcl2
from lark.exceptions import LarkError

from ci_modules import HCL_OPTIONS, ROOT


# All declared providers appear in the inventory. These three also have registry alerts.
WATCHED = ("hashicorp/azurerm", "Azure/azapi", "hashicorp/time")


def file_requirements(path):
    try:
        with path.open(encoding="utf-8") as stream:
            config = hcl2.load(stream, serialization_options=HCL_OPTIONS)
    except LarkError as exc:
        raise ValueError(f"Cannot read provider requirements in {path}: {exc}") from exc
    for terraform in config.get("terraform", []):
        for block in terraform.get("required_providers", []):
            for name, spec in block.items():
                # Terraform also accepts a legacy bare version constraint.
                if isinstance(spec, str):
                    spec = {"version": spec}
                provider = spec.get("source", f"hashicorp/{name}").lower()
                yield provider.removeprefix("registry.terraform.io/"), spec.get("version")


def inventory(modules):
    directories = (path for path in modules.iterdir() if path.is_dir())
    for directory in sorted(directories, key=lambda path: path.name):
        requirements = set()
        for path in directory.glob("*.tf"):
            requirements.update(file_requirements(path))
        for provider, constraint in sorted(requirements, key=lambda item: (item[0], item[1] or "")):
            yield {"module": directory.name, "provider": provider, "constraint": constraint}


def older_pessimistic_majors(constraints, latest_major):
    """Return each older major explicitly bounded by a ~> major.minor[.patch] clause."""
    majors = set()
    for constraint in constraints:
        for clause in constraint.split(","):
            match = re.fullmatch(r"~>\s*(\d+)\.\d+(?:\.\d+)?", clause.strip())
            if match and int(match[1]) < latest_major:
                majors.add(int(match[1]))
    return sorted(majors)


def check_registry(rows):
    for provider in WATCHED:
        constraints = sorted({row["constraint"] for row in rows
                              if row["provider"] == provider.lower() and row["constraint"]})
        with urlopen(f"https://registry.terraform.io/v1/providers/{provider}", timeout=30) as response:
            latest = json.load(response)["version"]
        latest_major = int(latest.split(".")[0])
        print(f"##vso[task.logissue type=warning]{provider} latest is {latest}. "
              f"Declared constraints: {'; '.join(constraints) or '(none)'}.", flush=True)
        for major in older_pessimistic_majors(constraints, latest_major):
            subprocess.run([
                "bash", str(ROOT / "scripts/ado-upsert-workitem.sh"), "--required",
                f"[Renovate] {provider} v{latest_major}.x available — pinned ~> {major}.x",
                "dependency",
                f"<p>Review {provider} {latest} before changing the provider constraints. "
                "See the provider-inventory artifact for the affected modules and their declarations.</p>",
            ], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-registry", action="store_true",
                        help="Read the JSONL inventory on stdin and file required major-version tickets.")
    if parser.parse_args().check_registry:
        check_registry([json.loads(line) for line in sys.stdin])
    else:
        for row in inventory(ROOT / "modules"):
            print(json.dumps(row))


if __name__ == "__main__":
    main()
