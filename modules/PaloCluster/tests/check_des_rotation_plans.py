#!/usr/bin/env python3
"""Compare complete managed-resource plans from terraform test -json -verbose.

No backend, state, Azure credentials, plan or apply is accessed by this reader.
These are fresh mock plans, not a migration proof against a live state.
"""
import argparse
import importlib.util
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    args = parser.parse_args()
    helper = Path(__file__).resolve().parents[3] / "scripts/test-connectivity-private-access.py"
    spec = importlib.util.spec_from_file_location("plan_contracts", helper)
    checks = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(checks)
    events = [json.loads(line) for line in args.log.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    summary = next(e["test_summary"] for e in reversed(events) if e.get("type") == "test_summary")
    if summary["status"] != "pass":
        raise ValueError(f"Tests did not pass: {summary}")
    raw = {e["@testrun"]: e["test_plan"] for e in events if e.get("type") == "test_plan"
           and e.get("@testfile", "").replace("\\", "/").endswith("/des_rotation.tftest.hcl")}
    plans = {name: checks.resources(plan) for name, plan in raw.items()}
    baseline = plans["rotation_default"]
    checks.require_same(baseline, plans["rotation_null"], "Explicit null must preserve every resource")
    key = "azurerm_key_vault_key.des[0]"
    expected = [f"/{key}/after/expiration_date",
                f"/{key}/after/rotation_policy/0/automatic/0/time_after_creation",
                f"/{key}/after/rotation_policy/0/automatic/0/time_before_expiry",
                f"/{key}/after/rotation_policy/0/expire_after"]
    for name in ("adopt_current_without_expiration", "after_external_rotation", "old_adoption_date_after_rotation"):
        delta = checks.differences(baseline, plans[name])
        if delta != expected:
            raise ValueError(f"Only key expiration and rotation may change ({name}): {delta}")
        checks.require_same(raw["rotation_default"]["output_changes"], raw[name]["output_changes"],
                            "All historical outputs must remain unchanged")
    delta = checks.differences(plans["adopt_current_without_expiration"], plans["after_external_rotation"])
    if delta != [f"/{key}/after/expiration_date"]:
        raise ValueError(f"External rotation must affect only the selected expiration: {delta}")
    checks.require_same(plans["after_external_rotation"], plans["old_adoption_date_after_rotation"],
                        "A past initial date must not change a later version's plan")
    print("DES plan contracts passed: defaults/outputs preserved; only key expiry/policy differ; "
          "all VM, DES, UAMI, RBAC, vault and anchor configurations identical.")


if __name__ == "__main__":
    main()
