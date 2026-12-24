#!/usr/bin/env python3
"""Exercise native AzureRM expiration diffs offline, using the module's mock plans.

Init can download signed provider packages. Every plan uses a new synthetic
local state, fake CLI token and a rejecting local proxy. No real CLI, backend,
refresh, Azure request, apply or consumer state is used. Artifacts remain in a
new temporary directory for inspection. This tests CustomizeDiff, not Azure
Read/Update timing or DES adoption; those require source review and Platform.
"""
import argparse
import base64
import copy
import http.server
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time


SUBSCRIPTION = "00000000-0000-0000-0000-000000000000"
TENANT = "00000000-0000-0000-0000-000000000001"
VERSION = "11111111111111111111111111111111"
ADDRESS = "azurerm_key_vault_key.des[0]"


class RejectProxy(http.server.BaseHTTPRequestHandler):
    attempts = 0

    def do_CONNECT(self):
        type(self).attempts += 1
        self.send_error(403, "Offline test: network requests are forbidden")

    do_GET = do_CONNECT
    do_POST = do_CONNECT

    def log_message(self, *args):
        pass


def fake_cli(directory):
    """Only local fake account/token responses; unsupported commands fail."""
    directory.mkdir()
    account = {"id": SUBSCRIPTION, "tenantId": TENANT, "isDefault": True,
               "state": "Enabled", "name": "Offline fixture",
               "user": {"type": "servicePrincipal", "name": "offline-fixture"}}
    claims = {"aud": "https://management.azure.com/", "tid": TENANT,
              "oid": "00000000-0000-0000-0000-000000000003",
              "appid": "00000000-0000-0000-0000-000000000002", "idtyp": "app",
              "nbf": int(time.time()) - 60, "exp": int(time.time()) + 3600}
    encode = lambda value: base64.urlsafe_b64encode(json.dumps(value).encode()).rstrip(b"=").decode()
    token = encode({"alg": "RS256", "typ": "JWT"}) + "." + encode(claims) + ".offline-not-a-signature"
    (directory / "token.json").write_text(json.dumps({
        "accessToken": token, "expiresOn": "2099-01-01 00:00:00.000000",
        "expires_on": 4070908800, "subscription": SUBSCRIPTION,
        "tenant": TENANT, "tokenType": "Bearer"}), encoding="utf-8")
    program = f'''import json, sys
from pathlib import Path
a = sys.argv[1:]
account = {account!r}
if a[0] == "version": print(json.dumps({{"azure-cli": "2.80.0"}}))
elif a[:2] == ["account", "get-access-token"]: print(Path(__file__).with_name("token.json").read_text())
elif a[:2] == ["account", "list"]: print(json.dumps([account]))
elif a[:2] == ["account", "show"]: print(json.dumps(account))
else: raise SystemExit("Unsupported fake CLI operation: " + repr(a))
'''
    if os.name == "nt":
        (directory / "az.py").write_text(program, encoding="utf-8")
        (directory / "az.cmd").write_text(
            f'@echo off\n"{sys.executable}" "{directory / "az.py"}" %*\n', encoding="utf-8")
    else:
        path = directory / "az"
        path.write_text(f"#!{sys.executable}\n" + program, encoding="utf-8")
        path.chmod(0o700)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path, help="Successful terraform test -json -verbose output")
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    parser.add_argument("--provider-version", choices=("4.77.0", "4.80.0"), default="4.80.0")
    args = parser.parse_args()
    if not args.terraform:
        parser.error("Terraform is required")
    executable = str(Path(args.terraform).resolve())
    events = [json.loads(line) for line in args.log.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    summary = next(e["test_summary"] for e in reversed(events) if e.get("type") == "test_summary")
    if summary["status"] != "pass":
        raise ValueError(f"Module tests did not pass: {summary}")
    plans = {e["@testrun"]: e["test_plan"] for e in events if e.get("type") == "test_plan"
             and e.get("@testfile", "").replace("\\", "/").endswith("/des_rotation.tftest.hcl")}

    def key_configuration(run):
        key = next(r["change"]["after"] for r in plans[run]["resource_changes"] if r["address"] == ADDRESS)
        config = {k: copy.deepcopy(key[k]) for k in ("name", "key_type", "key_size", "key_opts", "expiration_date", "rotation_policy")}
        # Only the vault is substituted: no real resource identifiers are used.
        config["key_vault_id"] = f"/subscriptions/{SUBSCRIPTION}/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-palo-test"
        config.update(count=1, lifecycle={"prevent_destroy": True})
        return config

    baseline = key_configuration("rotation_default")
    adopted = key_configuration("adopt_current_without_expiration")
    rotated = key_configuration("after_external_rotation")
    past = key_configuration("old_adoption_date_after_rotation")
    no_expiry = copy.deepcopy(baseline)
    no_expiry["expiration_date"] = None
    clear = copy.deepcopy(rotated)
    clear["expiration_date"] = None
    cases = [("legacy_default", baseline, baseline, ["no-op"]),
             ("adoption", no_expiry, adopted, ["update"]),
             ("adoption_repeat", adopted, adopted, ["no-op"]),
             ("external_rotation", rotated, rotated, ["no-op"]),
             ("past_initial_date", rotated, past, ["no-op"]),
             ("frozen_date_regression_control", rotated, adopted, ["update"]),
             ("expiration_removal_guard", rotated, clear, None)]

    work = Path(tempfile.mkdtemp(prefix="palo-des-provider-"))
    fake_cli(work / "fake-cli")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", ARM_PROVIDER_ENHANCED_VALIDATION="false",
               PATH=str(work / "fake-cli") + os.pathsep + os.defpath)
    if os.environ.get("TF_PLUGIN_CACHE_DIR"):
        env["TF_PLUGIN_CACHE_DIR"] = os.environ["TF_PLUGIN_CACHE_DIR"]
    # Windows command resolution also needs SystemRoot; inherited above.
    config = {"terraform": {"required_providers": {"azurerm": {
        "source": "hashicorp/azurerm", "version": "= " + args.provider_version}}},
        "provider": {"azurerm": {"features": {}, "subscription_id": SUBSCRIPTION,
                                  "use_cli": True, "use_msi": False, "resource_provider_registrations": "none"}},
        "resource": {"azurerm_key_vault_key": {"des": baseline}}}

    def run(arguments):
        return subprocess.run([executable, *arguments], cwd=work, env=env, capture_output=True,
                              text=True, encoding="utf-8", errors="replace", timeout=120)

    (work / "main.tf.json").write_text(json.dumps(config), encoding="utf-8")
    init = run(["init", "-backend=false", "-no-color"])
    if init.returncode:
        raise RuntimeError(init.stdout + init.stderr)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[name] = env[name.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""
    try:
        for name, previous, desired, actions in cases:
            config["resource"]["azurerm_key_vault_key"]["des"] = desired
            (work / "main.tf.json").write_text(json.dumps(config), encoding="utf-8")
            attrs = {k: v for k, v in previous.items() if k not in ("count", "lifecycle")}
            uri = "https://kv-palo-test.vault.azure.net/keys/" + attrs["name"]
            # As after AzureRM's latest-version refresh, expiry may be new but
            # state ID/version still reference the original version.
            attrs.update(id=uri + "/" + VERSION, version=VERSION, versionless_id=uri,
                         tags={}, not_before_date=None)
            state = {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000003",
                     "outputs": {}, "resources": [{"mode": "managed", "type": "azurerm_key_vault_key",
                     "name": "des", "provider": 'provider["registry.terraform.io/hashicorp/azurerm"]',
                     "instances": [{"index_key": 0, "schema_version": 0, "attributes": attrs}]}]}
            (work / "terraform.tfstate").write_text(json.dumps(state), encoding="utf-8")
            result = run(["plan", "-refresh=false", "-no-color", "-out=" + name + ".tfplan"])
            (work / (name + ".log")).write_text(result.stdout + result.stderr, encoding="utf-8")
            if actions is None:
                if result.returncode == 0 or "prevent_destroy" not in result.stderr:
                    raise AssertionError("Removing expiration must be blocked by prevent_destroy")
            else:
                if result.returncode:
                    raise RuntimeError(result.stdout + result.stderr)
                shown = run(["show", "-json", name + ".tfplan"])
                if shown.returncode:
                    raise RuntimeError(shown.stderr)
                plan = json.loads(shown.stdout)
                (work / (name + ".json")).write_text(shown.stdout, encoding="utf-8")
                changes = plan.get("resource_changes", [])
                if len(changes) != 1 or changes[0]["address"] != ADDRESS:
                    raise AssertionError(f"Unexpected resources in {name}")
                change = changes[0]["change"]
                if change["actions"] != actions or change.get("replace_paths"):
                    raise AssertionError(f"Unexpected actions in {name}: {change}")
            print(f"{name}: PASS ({actions or 'replacement rejected'})", flush=True)
        if RejectProxy.attempts:
            raise AssertionError(f"Provider attempted {RejectProxy.attempts} forbidden outbound requests")
        print(f"AzureRM {args.provider_version}: 7 native offline diff checks passed; zero outbound requests.")
    finally:
        server.shutdown()
        server.server_close()
        print(f"Synthetic artifacts: {work}")


if __name__ == "__main__":
    main()
