"""Validate literal synthetic publication bodies against resolved AzAPI schema.

Only backend-disabled init/validate are invoked. No plan/apply/Azure requests.
"""
import argparse
import json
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
    assert terraform, "Terraform executable required"
    module = Path(__file__).resolve().parents[1]
    work = args.work_dir.resolve()
    assert not work.is_relative_to(module), "Use a fresh external cache"
    work.mkdir(parents=True, exist_ok=False)
    events = [json.loads(line) for line in args.test_log.read_text(encoding="utf-8-sig").splitlines()]
    state = next(e["test_state"] for e in events if e["type"] == "test_state" and e["@testrun"] == "pilot")
    resources = {}
    for index, resource in enumerate(state["root_module"]["resources"]):
        if resource["mode"] != "managed" or resource["type"] != "azapi_resource":
            continue
        values = resource["values"]
        assert values["schema_validation_enabled"] is True
        resources[f"resource_{index}"] = {key: values[key] for key in ["type", "name", "parent_id", "body", "schema_validation_enabled", "response_export_values"]}
    assert len(resources) == 8  # API x2, policy x2, diagnostic x2, backend, tool.
    # Escape Terraform template sequences inside literal imported documents/XML.
    def literal(value):
        if isinstance(value, str):
            return value.replace("${", "$${").replace("%{", "%%{")
        if isinstance(value, dict):
            return {k: literal(v) for k, v in value.items()}
        if isinstance(value, list):
            return [literal(v) for v in value]
        return value
    config = {"terraform": {"required_providers": {"azapi": {"source": "Azure/azapi", "version": "= 2.14.0"}}}, "resource": {"azapi_resource": literal(resources)}}
    (work / "main.tf.json").write_text(json.dumps(config, indent=2), encoding="utf-8")
    shutil.copyfile(module / ".terraform.lock.hcl", work / ".terraform.lock.hcl")
    init = subprocess.run([terraform, "init", "-backend=false", "-input=false", f"-plugin-dir={module / '.terraform/providers'}"], cwd=work, capture_output=True, text=True, encoding="utf-8")
    assert init.returncode == 0, init.stdout + init.stderr
    result = subprocess.run([terraform, "validate", "-json"], cwd=work, capture_output=True, text=True, encoding="utf-8")
    report = json.loads(result.stdout)
    (work / "validation.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    assert result.returncode == 0 and report["valid"], report
    print("PASS: eight literal resource bodies accepted by AzAPI 2.14.0 native schema; no schema bypass. No Azure request.")


if __name__ == "__main__":
    main()
