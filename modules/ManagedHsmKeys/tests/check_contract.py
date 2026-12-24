"""Check synthetic plans and the destruction guard, without Azure or real state.

Run after `terraform test -json -verbose > test.jsonl`. A fresh scratch copy runs
an intentionally failing mock-only removal plan. No source lifecycle is weakened.
"""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("test_log", type=Path)
    parser.add_argument("--terraform", default="terraform")
    parser.add_argument("--work-dir", type=Path, required=True)
    args = parser.parse_args()
    terraform = shutil.which(args.terraform)
    assert terraform, "Terraform is required"
    module = Path(__file__).resolve().parents[1]
    work = args.work_dir.resolve()
    assert not work.is_relative_to(module), "Keep scratch work outside module sources"
    work.mkdir(parents=True, exist_ok=False)
    events = [json.loads(line) for line in args.test_log.read_text(encoding="utf-8-sig").splitlines()]
    summary = next(event["test_summary"] for event in events if event.get("type") == "test_summary")
    assert summary["status"] == "pass", summary
    plans = {event["@testrun"]: event["test_plan"] for event in events if event.get("type") == "test_plan"}
    for label in ("default_empty", "explicit_empty", "null_uses_empty_default"):
        assert not plans[label].get("resource_changes"), plans[label]
    creation = plans["two_keys"]["resource_changes"]
    resource_type = "azurerm_key_vault_managed_hardware_security_module_key"
    addresses = {f'{resource_type}.this["{key}"]' for key in ("prod", "nprd")}
    assert len(creation) == 2 and {change["address"] for change in creation} == addresses
    assert all(change["change"]["actions"] == ["create"] for change in creation)
    repeated = plans["reordered_operations"]["resource_changes"]
    assert {change["address"]: change["change"]["after"] for change in repeated} == {
        change["address"]: change["change"]["after"] for change in creation
    }, "Reordered operations must generate the same resource configuration"
    print(f"PASS: {summary['passed']} mocked tests; zero/two key plans and identical reordered operations", flush=True)

    for source in module.glob("*.tf"):
        shutil.copyfile(source, work / source.name)
    shutil.copyfile(module / ".terraform.lock.hcl", work / ".terraform.lock.hcl")
    (work / "tests").mkdir()
    (work / "tests" / "guard.tftest.hcl").write_text('''mock_provider "azurerm" {}
variables {
  managed_hsm_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example/providers/Microsoft.KeyVault/managedHSMs/hsm-example"
  keys = {
    prod = { name = "cmk-example-prod", key_size = 3072, key_opts = ["wrapKey", "unwrapKey"], expiration_date = "2028-12-16T23:59:59Z" }
    nprd = { name = "cmk-example-nprd", key_size = 2048, key_opts = ["wrapKey", "unwrapKey"], expiration_date = "2028-12-16T23:59:59Z" }
  }
}
run "create_mock" { command = apply }
run "unchanged_mock" { command = plan }
run "reject_removal" {
  command = plan
  variables { keys = {} }
}
''', encoding="utf-8")
    # Remove deployment configuration from child processes. Every test provider
    # is mocked; native provider use is confined to backend-disabled init.
    env = {key: value for key, value in os.environ.items() if not key.upper().startswith(("ARM_", "AZURE_", "TF_", "TG_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", CHECKPOINT_DISABLE="1")

    def command(*arguments):
        return subprocess.run([terraform, *arguments], cwd=work, env=env, capture_output=True,
                              text=True, encoding="utf-8", errors="replace", timeout=180)

    result = command("init", "-backend=false", "-input=false", f"-plugin-dir={module / '.terraform/providers'}")
    assert result.returncode == 0, result.stdout + result.stderr
    result = command("test", "-json", "-verbose")
    (work / "guard-result.jsonl").write_text(result.stdout + result.stderr, encoding="utf-8")
    events = [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
    unchanged = next(event["test_plan"] for event in events if event.get("@testrun") == "unchanged_mock" and event.get("type") == "test_plan")
    assert len(unchanged["resource_changes"]) == 2 and all(
        change["change"]["actions"] == ["no-op"] for change in unchanged["resource_changes"]
    ), unchanged
    errors = [event["diagnostic"] for event in events if event.get("@testrun") == "reject_removal" and event.get("type") == "diagnostic" and event["diagnostic"]["severity"] == "error"]
    assert result.returncode != 0 and len(errors) == 2 and all(
        error["summary"] == "Instance cannot be destroyed" and "prevent_destroy" in error["detail"] for error in errors
    ), result.stdout + result.stderr
    print("PASS: mock second plan has two no-ops; both key removals are blocked by prevent_destroy", flush=True)
    print("The expected teardown failure concerns mock-only bindings; no Azure key or real state was accessed.")


if __name__ == "__main__":
    main()
