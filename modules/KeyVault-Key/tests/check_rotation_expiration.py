#!/usr/bin/env python3
"""Check legacy mock plans and native AzureRM expiration ownership offline.

Use successful baseline/current terraform test -json -verbose logs. Provider
downloads are allowed at init. Plans use new synthetic state, fake CLI responses
and a rejecting proxy: no refresh, apply, real credentials or consumer state.
"""
import argparse
import copy
import http.server
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading

# Reuse the repository's existing offline provider harness, without modifying it.
spec = importlib.util.spec_from_file_location(
    "offline", Path(__file__).resolve().parents[2] / "PaloCluster/tests/check_des_provider.py")
offline = importlib.util.module_from_spec(spec)
spec.loader.exec_module(offline)


class RejectProxy(offline.RejectProxy):
    attempts = 0
    targets = []

    def do_CONNECT(self):
        type(self).targets.append(self.path.split("?")[0])
        super().do_CONNECT()

    do_GET = do_CONNECT
    do_POST = do_CONNECT


def read(path):
    plans, summary = {}, None
    with path.open(encoding="utf-8-sig") as stream:
        for line in stream:
            event = json.loads(line)
            if event.get("type") == "test_plan":
                plans[event["@testrun"]] = event["test_plan"]
            if event.get("type") == "test_summary":
                summary = event["test_summary"]
    if not summary or summary["status"] != "pass" or not summary["passed"]:
        raise AssertionError(f"Tests did not pass: {summary}")
    return plans


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("current", type=Path)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    args = parser.parse_args()
    if not args.terraform:
        parser.error("Terraform is required")
    old, new = read(args.baseline), read(args.current)
    for name, plan in old.items():
        before = {r["address"]: r["change"] for r in plan.get("resource_changes", [])}
        after = {r["address"]: r["change"] for r in new[name].get("resource_changes", [])}
        if before != after:
            raise AssertionError(f"Legacy resource configuration/address changed in {name}")
        if "output_changes" not in plan:
            if "output_changes" in new[name]:
                raise AssertionError(f"Invalid historical input unexpectedly gained outputs in {name}")
            continue
        outputs = new[name]["output_changes"]
        if outputs.keys() - plan["output_changes"].keys() != {"versions"}:
            raise AssertionError("Only the versions output may be added")
        if plan["output_changes"] != {k: outputs[k] for k in plan["output_changes"]}:
            raise AssertionError(f"Legacy outputs changed in {name}")
    print(f"PASS: {len(old)} historical mock plans retain all resources and existing outputs.", flush=True)

    module = Path(__file__).resolve().parents[1]
    source = module.joinpath("rotation-managed.tf").read_text(encoding="utf-8")
    lifecycle = re.search(r"lifecycle\s*\{([^{}]+)\}", source).group(1)
    ignored = re.search(r"ignore_changes\s*=\s*\[([^]]*)\]", lifecycle).group(1)
    ignored = [v.strip() for v in ignored.split(",") if v.strip()]
    if ignored != ["expiration_date"]:
        raise AssertionError("Only expiration_date may be ignored")
    if "ignore_changes" in module.joinpath("main.tf").read_text(encoding="utf-8"):
        raise AssertionError("Legacy expiration ownership must not change")
    fields = ("name", "key_vault_id", "key_type", "key_size", "curve", "key_opts",
              "not_before_date", "expiration_date", "tags", "rotation_policy")

    def configured(run):
        value = next(r["change"]["after"] for r in new[run]["resource_changes"]
                     if r["address"] == 'azurerm_key_vault_key.rotation_managed["in"]')
        result = {key: copy.deepcopy(value.get(key)) for key in fields}
        # curve is optional/computed: the mock invents it for RSA even though
        # the fixture input omits it. Do not turn read-only mock data into input.
        if result["key_type"] in ("RSA", "RSA-HSM"):
            result["curve"] = None
        return result

    initial = configured("rotation_owned_creation")
    rotated = copy.deepcopy(initial)
    rotated["expiration_date"] = "2030-05-01T00:00:00Z"
    changed_initial = copy.deepcopy(initial)
    changed_initial["expiration_date"] = "2030-06-01T00:00:00Z"
    cases = [
        ("creation_honors_expiration", None, initial, True, ["create"], None),
        ("initial_version_unchanged", initial, initial, True, ["no-op"], set()),
        ("rotated_expiration_preserved", rotated, initial, True, ["no-op"], set()),
        ("initial_input_is_creation_only", rotated, changed_initial, True, ["no-op"], set()),
        ("rotation_policy_still_managed", rotated, configured("changed_rotation_policy"), True, ["update"], {"rotation_policy"}),
        ("operations_still_managed", rotated, configured("changed_operations"), True, ["update"], {"key_opts"}),
        ("tags_still_managed", rotated, configured("changed_tags"), True, ["update"], {"tags"}),
        ("legacy_initial_unchanged", initial, initial, False, ["no-op"], set()),
        ("legacy_frozen_expiry_control", rotated, initial, False, ["update"], {"expiration_date"}),
    ]
    work = Path(tempfile.mkdtemp(prefix="key-rotation-expiration-"))
    offline.fake_cli(work / "fake-cli")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", CHECKPOINT_DISABLE="1", ARM_PROVIDER_ENHANCED_VALIDATION="false",
               PATH=str(work / "fake-cli") + os.pathsep + os.defpath)
    if os.environ.get("TF_PLUGIN_CACHE_DIR"):
        env["TF_PLUGIN_CACHE_DIR"] = os.environ["TF_PLUGIN_CACHE_DIR"]
    executable = str(Path(args.terraform).resolve())
    config = {"terraform": {"required_providers": {"azurerm": {"source": "hashicorp/azurerm", "version": "= 4.81.0"}}},
              "provider": {"azurerm": {"features": {}, "subscription_id": offline.SUBSCRIPTION,
                                       "use_cli": True, "use_msi": False, "resource_provider_registrations": "none"}}}

    def run(arguments):
        result = subprocess.run([executable, *arguments], cwd=work, env=env, capture_output=True,
                                text=True, encoding="utf-8", errors="replace", timeout=120)
        if result.returncode:
            raise RuntimeError(result.stdout + result.stderr)
        return result.stdout

    work.joinpath("main.tf.json").write_text(json.dumps(config), encoding="utf-8")
    run(["init", "-backend=false", "-no-color"])
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[name] = env[name.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""
    try:
        for label, previous, desired, opt_in, actions, changed in cases:
            name = "rotation_managed" if opt_in else "this"
            arguments = dict(desired, for_each={"in": True})
            if opt_in:
                arguments["lifecycle"] = {"ignore_changes": ignored}
            config["resource"] = {"azurerm_key_vault_key": {name: arguments}}
            work.joinpath("main.tf.json").write_text(json.dumps(config), encoding="utf-8")
            resources = []
            if previous is not None:
                attrs = copy.deepcopy(previous)
                # Native SDK state stores an unused rotation trigger as "";
                # mocked plans represent it as null. Reproduce native state.
                for policy in attrs.get("rotation_policy", []):
                    for automatic in policy.get("automatic", []):
                        for trigger in ("time_after_creation", "time_before_expiry"):
                            if automatic.get(trigger) is None:
                                automatic[trigger] = ""
                uri = "https://kv-test.vault.azure.net/keys/" + attrs["name"]
                # Read in AzureRM 4.81 retains ID/version while observing the
                # latest version's expiration. Reproduce that state shape.
                attrs.update(id=uri + "/" + offline.VERSION, version=offline.VERSION, versionless_id=uri)
                resources = [{"mode": "managed", "type": "azurerm_key_vault_key", "name": name,
                              "provider": 'provider["registry.terraform.io/hashicorp/azurerm"]',
                              "instances": [{"index_key": "in", "schema_version": 0, "attributes": attrs}]}]
            state = {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000009",
                     "outputs": {}, "resources": resources}
            work.joinpath("terraform.tfstate").write_text(json.dumps(state), encoding="utf-8")
            result = run(["plan", "-refresh=false", "-no-color", "-out=" + label + ".tfplan"])
            if RejectProxy.attempts:
                raise AssertionError(f"Outbound plan requests blocked: {RejectProxy.targets}")
            work.joinpath(label + ".log").write_text(result, encoding="utf-8")
            shown = run(["show", "-json", label + ".tfplan"])
            work.joinpath(label + ".json").write_text(shown, encoding="utf-8")
            changes = json.loads(shown)["resource_changes"]
            if len(changes) != 1 or changes[0]["address"] != f'azurerm_key_vault_key.{name}["in"]':
                raise AssertionError(f"Unexpected key address or additional resources in {label}")
            change = changes[0]["change"]
            if change["actions"] != actions or change.get("replace_paths"):
                raise AssertionError(f"Unexpected lifecycle action in {label}: {change['actions']}")
            if previous is None:
                if change["after"]["expiration_date"] != initial["expiration_date"]:
                    raise AssertionError("Creation must retain the configured expiration")
            else:
                delta = {k for k in fields if change["before"].get(k) != change["after"].get(k)}
                if delta != changed:
                    raise AssertionError(f"Unexpected changes in {label}: {delta}")
                if opt_in and change["after"]["expiration_date"] != previous["expiration_date"]:
                    raise AssertionError("The observed expiration must be retained, including during another update")
            print(f"{label}: PASS ({actions})", flush=True)
        if RejectProxy.attempts:
            raise AssertionError(f"Outbound requests blocked: {RejectProxy.targets}")
        print("AzureRM 4.81.0: nine native offline checks passed; zero outbound plan requests.")
    finally:
        server.shutdown()
        server.server_close()
        print(f"Synthetic artifacts: {work}")


if __name__ == "__main__":
    main()
