"""Probe AzAPI 2.14.0's embedded schema using only backend-disabled init/validate.

Consumes the SYNTHETIC terraform test -json -verbose log, never a consumer state.
No plan, apply, provider configuration, credentials or Azure requests are used.
The isolated work directory is retained for inspection; use an external cache.
"""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import shutil
import subprocess

from check_plan_actions import check_api, check_backend


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("test_log", type=Path)
    parser.add_argument("--terraform", default="terraform")
    parser.add_argument("--work-dir", type=Path, required=True)
    args = parser.parse_args()
    terraform = shutil.which(args.terraform)
    assert terraform, "Terraform executable not found"
    module = Path(__file__).resolve().parents[1]
    plugins = module / ".terraform" / "providers"
    assert plugins.is_dir(), "Initialize the module with AzAPI 2.14.0 first"
    with args.test_log.open(encoding="utf-8-sig") as stream:
        for line in stream:
            event = json.loads(line)
            if event.get("type") == "test_state" and event.get("@testrun") == "create_publication":
                resources = {resource["address"]: resource["values"] for resource in event["test_state"]["root_module"]["resources"]}
                values = resources["azapi_resource.this"]
                backend = resources["azapi_resource.backend"]
                break
        else:
            raise AssertionError("Missing synthetic create_publication state in test log")
    check_api(values)
    check_backend(backend)
    work = args.work_dir.resolve()
    assert not work.is_relative_to(module), "Keep the schema probe outside module sources"
    # A new directory prevents overwriting existing sources or reading any state.
    work.mkdir(parents=True, exist_ok=False)
    config = {
        "terraform": {"required_providers": {"azapi": {"source": "Azure/azapi", "version": "= 2.14.0"}}},
        "resource": {"azapi_resource": {"this": {
            key: values[key] for key in ["type", "name", "parent_id", "body", "schema_validation_enabled", "response_export_values"]
        }}},
    }
    config["resource"]["azapi_resource"]["backend"] = {
        key: backend[key] for key in ["type", "name", "parent_id", "body", "schema_validation_enabled", "response_export_values"]
    }
    config_path = work / "main.tf.json"
    config_path.write_text(json.dumps(config, indent=2), encoding="utf-8")
    shutil.copyfile(module / ".terraform.lock.hcl", work / ".terraform.lock.hcl")
    init = subprocess.run([terraform, "init", "-backend=false", "-input=false", f"-plugin-dir={plugins}"], cwd=work, capture_output=True, text=True, encoding="utf-8")
    assert init.returncode == 0, init.stdout + init.stderr
    cases = [
        # Isolate each API schema omission; backend schema validation stays on.
        ("dictionary_and_backend_with_workaround", False, False, True, True, None),
        ("dictionary_with_embedded_schema", True, False, False, False, "properties.mcpProperties.endpoints"),
        ("legacy_array_with_embedded_schema", True, True, False, True, None),
        ("backend_reference_with_embedded_schema", True, True, True, False, "backendId"),
    ]
    for name, schema_enabled, legacy_array, backend_reference, expected_valid, error_field in cases:
        resource = config["resource"]["azapi_resource"]["this"]
        resource["body"] = deepcopy(values["body"])
        resource["schema_validation_enabled"] = schema_enabled
        if not backend_reference:
            resource["body"]["properties"].pop("backendId")
        if legacy_array:
            resource["body"]["properties"]["mcpProperties"]["endpoints"] = [{"name": "message", "uriTemplate": "/mcp"}]
        config_path.write_text(json.dumps(config, indent=2), encoding="utf-8")
        result = subprocess.run([terraform, "validate", "-json"], cwd=work, capture_output=True, text=True, encoding="utf-8")
        report = json.loads(result.stdout)
        (work / f"{name}.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        assert report["valid"] is expected_valid and result.returncode == (0 if expected_valid else 1), report
        if not expected_valid:
            errors = [item for item in report["diagnostics"] if item["severity"] == "error"]
            assert len(errors) == 1 and error_field in errors[0]["detail"], errors
        print(f"{name}: expected local valid={expected_valid}")
    print("AzAPI 2.14.0 API schema omissions reproduced; API-only workaround and strict backend/TLS schema accepted locally.")
    print("No PUT or MCP request was sent. Exact backend routing, tools discovery and a real second plan remain consumer checks.")


if __name__ == "__main__":
    main()
