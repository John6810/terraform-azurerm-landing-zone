#!/usr/bin/env python3
"""CI gate: mocked lifecycle/state inspection followed by native offline plans."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

MODULE = Path(__file__).resolve().parents[1]
ADDRESS = 'azapi_resource.this["appgw-network-isolation"]'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    args = parser.parse_args()
    assert args.terraform, "Terraform is required"
    terraform = str(Path(args.terraform).resolve())
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("ARM_", "AZURE_", "TF_", "TG_"))}
    env.update(CHECKPOINT_DISABLE="1", TF_INPUT="false", TF_IN_AUTOMATION="true", PATH=os.defpath)
    report = Path(tempfile.mkdtemp(prefix="features-contract-")) / "mock.jsonl"
    with report.open("w", encoding="utf-8") as stream:
        result = subprocess.run([terraform, "test", "-json", "-verbose"], cwd=MODULE, env=env, stdout=stream, stderr=subprocess.STDOUT)
    assert result.returncode == 0, f"Mock tests failed; inspect {report}"
    plans, states, summary = {}, {}, None
    for line in report.read_text(encoding="utf-8").splitlines():
        event = json.loads(line)
        assert event.get("diagnostic", {}).get("severity") != "error", "Unexpected test diagnostic"
        if event.get("type") == "test_plan":
            plans[event["@testrun"]] = event["test_plan"]
        if event.get("type") == "test_state":
            states[event["@testrun"]] = event["test_state"]
        if event.get("type") == "test_summary":
            summary = event["test_summary"]
    assert summary and summary["status"] == "pass" and summary["passed"] == 24, summary
    assert not plans["empty_by_default"].get("resource_changes")
    one = plans["one_registered_feature"]["resource_changes"]
    assert len(one) == 1 and one[0]["address"] == ADDRESS and one[0]["type"] == "azapi_resource"
    assert one[0]["change"]["after"]["body"] == {"properties": {"state": "Registered"}}
    assert set(plans["one_registered_feature"]["output_changes"]) == {"feature_ids", "feature_states", "all_registered"}
    pending = states["registration_response_not_ready"]
    retained = pending["root_module"]["resources"]
    assert len(retained) == 1 and retained[0]["address"] == ADDRESS
    values = retained[0]["values"]
    assert values["id"] and values["body"]["properties"]["state"] == "Registered"
    assert values["output"]["properties"]["state"] == "Registering", "Response must not be replaced by desired state"
    assert not pending.get("outputs", {}).get("all_registered", {}).get("value", False), "Failed registration published usable readiness"
    assert not states["forget_mock_registration"]["root_module"].get("resources"), "Mock state was not safely forgotten"
    print("PASS: 24 mock cases; exact registration scope/body; not-ready response retains its object and publishes no success; synthetic state forgotten without deletion.", flush=True)
    spec = importlib.util.spec_from_file_location("features_native", Path(__file__).with_name("native_contract.py"))
    native = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(native)
    native.run(terraform)
    print(f"PASS SubscriptionFeatures offline contract gate. Mock report: {report}", flush=True)


if __name__ == "__main__":
    main()
