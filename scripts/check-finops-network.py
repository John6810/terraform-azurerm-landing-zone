#!/usr/bin/env python3
"""Check FinOps Storage network profiles using Terraform mock plans and Checkov.

No Azure credentials, backend, live plan or apply. A source-only baseline must
never suppress these evaluated-plan checks. Negative profiles prove enforcement.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
TEST_FILE = Path("tests/network_security.tftest.hcl")
RESOURCE = "azurerm_storage_account.this"
CHECKS = {"CKV_AZURE_35", "CKV_AZURE_36"}
EXPECTED_FAILURES = {
    "management_network": set(),
    "allow_action": {"CKV_AZURE_35"},
    "missing_trusted_services": {"CKV_AZURE_36"},
}
PROFILES = {"legacy_network", *EXPECTED_FAILURES}


def storage_plan(event, terraform_version):
    """Project the actual Storage change into Checkov's Terraform plan format.

    Terraform test emits resource_changes, without show -json's planned_values.
    Values are copied verbatim from change.after; no desired values are injected.
    The scan is deliberately limited to this resource and the two network rules.
    """
    plan = event["test_plan"]
    changes = [item for item in plan["resource_changes"] if item["address"] == RESOURCE]
    if len(changes) != 1 or changes[0]["type"] != "azurerm_storage_account":
        raise ValueError("Expected exactly one actual FinOps Storage plan change")
    change = changes[0]
    values = change["change"]["after"]
    if not isinstance(values.get("public_network_access_enabled"), bool):
        raise ValueError("Storage public access must be known in the mock plan")
    if not isinstance(values.get("network_rules"), list):
        raise ValueError("Storage network rules must be known in the mock plan")
    for rule in values["network_rules"]:
        if not isinstance(rule.get("default_action"), str) or not isinstance(rule.get("bypass"), list):
            raise ValueError("Firewall default_action and bypass must be evaluated")
    resource = {key: change[key] for key in ("address", "mode", "type", "name", "provider_name")}
    resource["values"] = values
    return {
        "format_version": plan["plan_format_version"],
        "terraform_version": terraform_version,
        "resource_changes": changes,
        "planned_values": {"root_module": {"resources": [resource]}},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    parser.add_argument("--checkov", default=shutil.which("checkov"))
    parser.add_argument("--work-dir", type=Path, required=True)
    parser.add_argument("--provider-lockfile", type=Path)
    parser.add_argument("--provider-cache", type=Path)
    args = parser.parse_args()
    if not args.terraform or not args.checkov or not shutil.which(args.terraform) or not shutil.which(args.checkov):
        parser.error("Terraform >= 1.12 and Checkov must be installed")
    work = args.work_dir.resolve()
    if work.is_relative_to(ROOT) or work.exists():
        parser.error("Use a NEW work directory outside the repository")
    work.mkdir(parents=True)
    reports = work / "reports"
    reports.mkdir()
    shutil.copytree(ROOT / "modules", work / "modules", ignore=shutil.ignore_patterns(
        ".terraform", ".terraform.lock.hcl", "*.tfstate*", "*.tfplan", "__pycache__"))
    module = work / "modules/FinOpsHub"
    text = (module / TEST_FILE).read_text(encoding="utf-8")
    runs = re.findall(r'(?m)^run\s+"([^"]+)"\s*\{', text)
    commands = re.findall(r'(?m)^\s*command\s*=\s*(\w+)', text)
    if set(runs) != PROFILES or len(runs) != len(PROFILES) or commands != ["plan"] * len(PROFILES):
        raise ValueError("Expected exactly the four explicit plan-only network profiles")
    if 'mock_provider "azurerm" {}' not in text or 'mock_provider "time" {}' not in text:
        raise ValueError("All Azure/time operations must be mocked")
    if args.provider_lockfile:
        shutil.copyfile(args.provider_lockfile, module / ".terraform.lock.hcl")
    cache = args.provider_cache or work / "provider-cache"
    cache.mkdir(parents=True, exist_ok=True)
    env = {key: value for key, value in os.environ.items()
           if not key.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_", "BC_", "CKV_", "CHECKOV_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", TF_PLUGIN_CACHE_DIR=str(cache.resolve()),
               PYTHONUTF8="1", PYTHONIOENCODING="utf-8")

    def run(command, name, cwd):
        result = subprocess.run(command, cwd=cwd, env=env, capture_output=True,
                                text=True, encoding="utf-8", errors="replace", timeout=600)
        (reports / (name + ".stdout.log")).write_text(result.stdout, encoding="utf-8")
        (reports / (name + ".stderr.log")).write_text(result.stderr, encoding="utf-8")
        return result

    result = run([args.terraform, "init", "-backend=false", "-input=false", "-no-color"], "init", module)
    if result.returncode:
        raise RuntimeError(f"Backend-free init failed; see {work}")
    result = run([args.terraform, "test", "-json", "-verbose", "-filter=" + str(TEST_FILE)], "mock-tests", module)
    if result.returncode:
        raise RuntimeError(f"Mock network profiles failed; see {work}")
    events = [json.loads(line) for line in result.stdout.splitlines() if line.strip()]
    summaries = [event["test_summary"] for event in events if event.get("type") == "test_summary"]
    if len(summaries) != 1 or summaries[0] != {"status": "pass", "passed": 4, "failed": 0, "errored": 0, "skipped": 0}:
        raise ValueError("All four mock profiles must execute successfully; an empty run is not success")
    version = next(event["terraform"] for event in events if event.get("type") == "version")
    plans = {event["@testrun"]: storage_plan(event, version) for event in events if event.get("type") == "test_plan"}
    if set(plans) != PROFILES:
        raise ValueError("Missing or unexpected profile plan events")
    for name, plan in plans.items():
        (reports / (name + ".json")).write_text(json.dumps(plan, indent=2), encoding="utf-8")

    # An explicit empty config and external cwd prevent inherited repository
    # skip rules/baselines from turning an untested profile into a green result.
    config = work / "checkov.yaml"
    config.write_text("{}\n", encoding="utf-8")
    report = []
    for name, expected_failures in EXPECTED_FAILURES.items():
        result = run([args.checkov, "--framework", "terraform_plan", "--file", str(reports / (name + ".json")),
                      "--config-file", str(config), "--check", ",".join(sorted(CHECKS)),
                      "--skip-download", "--output", "json"], "checkov-" + name, work)
        output = json.loads(result.stdout)
        if not isinstance(output, dict) or "results" not in output:
            raise ValueError(f"{name}: Checkov returned no resource/check results; see {work}")
        results = output["results"]
        passed, failed = results["passed_checks"], results["failed_checks"]
        if results.get("skipped_checks") or results.get("parsing_errors"):
            raise ValueError(f"{name}: skipped checks or parsing errors are not accepted")
        if len(passed) + len(failed) != 2 or {item["check_id"] for item in passed + failed} != CHECKS:
            raise ValueError(f"{name}: both network checks must actually execute")
        failures = {item["check_id"] for item in failed}
        if failures != expected_failures or result.returncode != (1 if expected_failures else 0):
            raise ValueError(f"{name}: expected failures {expected_failures}, got {failures}; see {work}")
        row = {"profile": name, "passed": sorted(CHECKS - failures), "expected_failures": sorted(failures)}
        report.append(row)
        print(json.dumps(row), flush=True)
    (reports / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("Legacy compatibility preserved; Management passed both checks; both noncompliant controls were rejected.")


if __name__ == "__main__":
    main()
