"""Check synthetic test plans, native schema validation and mocked guard failures.

No real state, credentials, unmocked plan/apply or Azure calls. Native provider use
is limited to init/validate. Work directories are new and retained for inspection.
"""
import argparse
from copy import deepcopy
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
    # Never inherit deployment configuration. The only apply below has AzAPI
    # mocked; no real provider configuration, authentication or state is read.
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("ARM_", "AZURE_", "TF_", "TG_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", CHECKPOINT_DISABLE="1")
    plans, summary = {}, None
    for line in args.test_log.read_text(encoding="utf-8-sig").splitlines():
        event = json.loads(line)
        if event.get("type") == "test_plan":
            plans[event["@testrun"]] = event["test_plan"]
        if event.get("type") == "test_summary":
            summary = event["test_summary"]
    assert summary and summary["status"] == "pass", summary
    creation = plans["one_basic_host"]["resource_changes"]
    assert len(creation) == 1 and creation[0]["address"] == "azapi_resource.this"
    assert creation[0]["change"]["actions"] == ["create"]
    values = creation[0]["change"]["after"]
    assert values["type"] == "Microsoft.CognitiveServices/accounts/projects/capabilityHosts@2026-09-01"
    assert values["body"] == {"properties": {"capabilityHostKind": "Agents"}}
    assert not values["schema_validation_enabled"]
    assert set(plans["one_basic_host"]["output_changes"]) == {"id"}
    unchanged = plans["unchanged_mock_host"]["resource_changes"]
    assert len(unchanged) == 1 and unchanged[0]["change"]["actions"] == ["no-op"]
    unknown = next(r for r in plans["unknown_project_id"]["resource_changes"] if r["address"] == "module.host.azapi_resource.this")
    assert unknown["change"]["after_unknown"]["parent_id"] is True
    print(f"PASS: {summary['passed']} mock tests; one creation, no-op repeat, unknown parent ID and exact Basic body", flush=True)

    def command(directory, *arguments):
        return subprocess.run([terraform, *arguments], cwd=directory, env=env,
                              capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=120)

    def initialize(directory):
        shutil.copyfile(module / ".terraform.lock.hcl", directory / ".terraform.lock.hcl")
        result = command(directory, "init", "-backend=false", "-input=false", f"-plugin-dir={module / '.terraform/providers'}")
        assert result.returncode == 0, result.stdout + result.stderr

    schema = work / "schema"
    schema.mkdir()
    config = {
        "terraform": {"required_providers": {"azapi": {"source": "Azure/azapi", "version": "= 2.14.0"}}},
        "resource": {"azapi_resource": {"this": {key: values[key] for key in
            ["type", "parent_id", "name", "body", "schema_validation_enabled", "response_export_values"]}}},
    }
    path = schema / "main.tf.json"
    path.write_text(json.dumps(config), encoding="utf-8")
    initialize(schema)
    for label, enabled, body, valid in [
        ("requested_body_with_exception", False, values["body"], True),
        ("requested_body_strict_schema", True, values["body"], False),
        ("known_type_without_omitted_field", True, {"properties": {}}, True),
    ]:
        config["resource"]["azapi_resource"]["this"].update(schema_validation_enabled=enabled, body=deepcopy(body))
        path.write_text(json.dumps(config), encoding="utf-8")
        result = command(schema, "validate", "-json")
        report = json.loads(result.stdout)
        (schema / f"{label}.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        assert report["valid"] is valid and result.returncode == (0 if valid else 1), report
        if not valid:
            errors = [d for d in report["diagnostics"] if d["severity"] == "error"]
            assert len(errors) == 1 and "capabilityHostKind" in errors[0]["detail"], errors
        print(f"PASS native validate: {label} -> valid={valid}", flush=True)

    # These are deliberately failing Terraform tests, isolated from the ordinary
    # passing CI suite. -replace forces replacement even with a mock provider.
    guard = work / "guards"
    guard.mkdir()
    for source in module.glob("*.tf"):
        shutil.copyfile(source, guard / source.name)
    tests = guard / "tests"
    tests.mkdir()
    base = f'''mock_provider "azapi" {{}}
variables {{
  project_id = "{values['parent_id']}"
  name = "{values['name']}"
}}
'''
    initialize(guard)
    for label, content, expected in [
        ("null_name", 'run "reject" {\n command = plan\n variables { name = null }\n}', "may not be set to null"),
        ("null_project", 'run "reject" {\n command = plan\n variables { project_id = null }\n}', "may not be set to null"),
        ("replacement", 'run "create_mock" { command = apply }\nrun "reject" {\n command = plan\n plan_options { replace = [azapi_resource.this] }\n}', "cannot be destroyed"),
    ]:
        (tests / "guard.tftest.hcl").write_text(base + content, encoding="utf-8")
        result = command(guard, "test", "-json")
        (guard / f"{label}.jsonl").write_text(result.stdout + result.stderr, encoding="utf-8")
        events = [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
        diagnostics = [e["diagnostic"] for e in events if e.get("type") == "diagnostic" and e.get("@testrun") == "reject"]
        assert result.returncode != 0 and any(expected in d["summary"] + d["detail"] for d in diagnostics), result.stdout + result.stderr
        print(f"PASS expected mock-only failure: {label}", flush=True)
    print("No Azure PUT/import/read or real state was used; service acceptance and actual import remain consumer checks.")


if __name__ == "__main__":
    main()
