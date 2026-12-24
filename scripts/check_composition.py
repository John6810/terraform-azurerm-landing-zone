#!/usr/bin/env python3
"""Check migrated composition and caller-owned resource groups without Azure."""
import argparse
from pathlib import Path

import hcl2
from hcl2.utils import SerializationOptions

ROOT = Path(__file__).resolve().parents[1]
HCL_OPTIONS = SerializationOptions(strip_string_quotes=True, with_comments=False, explicit_blocks=False)
# Ownership contracts, not copies of canonical resource bodies.
CONTRACTS = {
    "KeyVaultStack": ({"kv": "../KeyVault", "pe": "../PrivateEndpoint"},
                      {"azurerm_key_vault", "azurerm_private_endpoint", "azurerm_resource_group"}),
    "PaloCluster": ({"kv": "../KeyVault"}, {"azurerm_key_vault"}),
    "NetworkStack": ({}, {"azurerm_resource_group"}),
}


def findings(root):
    result = []
    for name, (required, forbidden) in CONTRACTS.items():
        directory = root / "modules" / name
        calls = {}
        paths = sorted(directory.glob("*.tf"))
        if not paths:
            result.append((directory, "Missing module configuration"))
            continue
        for path in paths:
            with path.open(encoding="utf-8") as stream:
                config = hcl2.load(stream, serialization_options=HCL_OPTIONS)
            for block in config.get("module", []):
                for label, call in block.items():
                    calls[label] = (path, call)
                    if "azurerm_resource_group" in forbidden and call.get("source") == "../ResourceGroup":
                        result.append((path, "Resource group must remain caller-owned"))
            for block in config.get("resource", []):
                for kind in block:
                    if kind in forbidden:
                        result.append((path, f"Unexpected inline {kind}; preserve composed/caller ownership"))
        for label, source in required.items():
            path, call = calls.get(label, (directory, {}))
            if call.get("source") != source:
                result.append((path, f"module.{label} must compose {source}"))
            elif call.get("resource_group_name") != "${var.resource_group_name}":
                result.append((path, f"module.{label} must use the caller's resource_group_name"))
    return result


def warning(path, message):
    def escape(value):
        return str(value).replace("%", "%AZP25").replace("\r", "%0D").replace("\n", "%0A").replace("]", "%5D").replace(";", "%3B")
    print(f"##vso[task.logissue type=warning;sourcepath={escape(path)}]{escape(message)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true")
    args = parser.parse_args()
    print("##[group]Composition ownership checks")
    issues = findings(ROOT)
    for path, message in issues:
        warning(path.relative_to(ROOT).as_posix(), message)
    print(f"Composition ownership: {len(issues)} finding(s)")
    print("##[endgroup]")
    return int(bool(issues) and args.strict)


if __name__ == "__main__":
    raise SystemExit(main())
