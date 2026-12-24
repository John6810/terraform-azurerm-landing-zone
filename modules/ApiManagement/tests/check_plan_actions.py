"""Verify action-level behavior from offline `terraform test -json -verbose` output.

Usage: python tests/check_plan_actions.py <test-log.jsonl>
Only reads the supplied synthetic test log; does not invoke Terraform or Azure.
"""
import json
from pathlib import Path
import sys


def main():
    expected = {
        "unchanged_service": ["no-op"],
        "update_tags_in_place": ["update"],
        "disable_public_access_on_existing_service": ["update"],
    }
    found = set()
    summary = None
    with Path(sys.argv[1]).open(encoding="utf-8-sig") as stream:
        for line in stream:
            event = json.loads(line)
            if event.get("type") == "test_summary":
                summary = event["test_summary"]
            name = event.get("@testrun")
            if event.get("type") != "test_plan" or name not in expected:
                continue
            changes = event["test_plan"].get("resource_changes", [])
            assert len(changes) == 1, (name, "Expected exactly the native service")
            resource = changes[0]
            assert resource["address"] == "azurerm_api_management.this", name
            assert resource["change"]["actions"] == expected[name], (name, resource["change"]["actions"])
            assert not resource["change"].get("replace_paths"), name
            found.add(name)
            print(f"{name}: {expected[name]}, no replacement")
    assert found == set(expected), ("Missing test plans", set(expected) - found)
    assert summary and summary["status"] == "pass", ("Test suite did not pass", summary)
    print("Offline action checks passed; this is not an Azure deployment test.")


if __name__ == "__main__":
    main()
