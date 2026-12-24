#!/usr/bin/env python3
"""Native offline diffs, using newly generated synthetic state and no Azure I/O.

Requires the bundled baseline sources and initialized/downloadable Terraform tools.
The Key Vault data read is replaced only in temporary test copies; the mock
suite independently exercises that read and its validation. No real PFX,
private key, password or consumer state is accepted as an argument.
"""
import argparse
import base64
import copy
from datetime import datetime, timedelta, timezone
import hashlib
import http.server
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading

REPO = Path(__file__).resolve().parents[3]
SUB = "00000000-0000-0000-0000-000000000000"
TENANT = "00000000-0000-0000-0000-000000000001"
DOMAIN = f"/subscriptions/{SUB}/resourceGroups/rg-fixture-domain/providers/Microsoft.AAD/domainServices/aadds-fixture"
REPLICA = "00000000-0000-0000-0000-000000000002"
DOMAIN_ADDR = "azurerm_active_directory_domain_service.this"

# Reuse the repository's established rejecting proxy, fake authentication CLI
# and SDK-state defaults. Importing this helper does not run its WAF tests.
spec = importlib.util.spec_from_file_location("offline_support", REPO / "scripts/check-waf-native.py")
support = importlib.util.module_from_spec(spec)
spec.loader.exec_module(support)


def payload(version):
    return {
        "pfx_certificate": base64.b64encode(f"synthetic-not-a-certificate-v{version}".encode()).decode(),
        "pfx_certificate_password": hashlib.sha256(f"public synthetic test label v{version}".encode()).hexdigest(),
    }


def sensitive_paths(marks, path=None):
    path = path or []
    if marks is True:
        return [path]
    if isinstance(marks, dict):
        return [p for key, value in marks.items() for p in sensitive_paths(value, path + [{"type": "get_attr", "value": key}])]
    if isinstance(marks, list):
        return [p for index, value in enumerate(marks) for p in sensitive_paths(value, path + [{"type": "index", "value": {"type": "number", "value": index}}])]
    return []


def managed(plan):
    return {r["address"]: r for r in plan["resource_changes"] if r["mode"] == "managed"}


def synthetic_state(plan, schemas):
    groups = {}
    stamp = datetime(2026, 10, 23, tzinfo=timezone.utc)
    resources = managed(plan)
    assert set(resources) == {DOMAIN_ADDR, "time_static.time", 'module.lock.azurerm_management_lock.this["this"]'}
    for r in resources.values():
        schema = schemas[r["provider_name"]]["resource_schemas"][r["type"]]
        attrs = copy.deepcopy(r["change"]["after"])
        if r["type"] != "time_static":
            attrs = support.fill_sdk(attrs, schema["block"])
        if r["type"] == "time_static":
            attrs.update(id="2026-10-23T00:00:00Z", rfc3339="2026-10-23T00:00:00Z", year=2026, month=10,
                         day=23, hour=0, minute=0, second=0, unix=int(stamp.timestamp()))
        elif r["type"] == "azurerm_active_directory_domain_service":
            attrs.update(id=DOMAIN + "/initialReplicaSetId/" + REPLICA, resource_id=DOMAIN,
                         deployment_id="00000000-0000-0000-0000-000000000003")
            attrs["initial_replica_set"][0].update(id=REPLICA, domain_controller_ip_addresses=["10.20.1.4", "10.20.1.5"])
            attrs["tags"] = {"CreatedOn": (stamp + timedelta(hours=1)).strftime("%d-%m-%Y %H:%M")}
        elif r["type"] == "azurerm_management_lock":
            attrs.update(scope=DOMAIN, id=DOMAIN + "/providers/Microsoft.Authorization/locks/fixture-domain-lock")
        key = (r.get("module_address", ""), r["type"], r["name"])
        group = groups.setdefault(key, {"mode": "managed", "type": r["type"], "name": r["name"],
                                       "provider": 'provider["' + r["provider_name"] + '"]', "instances": []})
        if key[0]:
            group["module"] = key[0]
        instance = {"schema_version": schema.get("version", 0), "attributes": attrs,
                    "sensitive_attributes": sensitive_paths(r["change"].get("after_sensitive", {}))}
        if "index" in r:
            instance["index_key"] = r["index"]
        group["instances"].append(instance)
    return {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000023", "outputs": {}, "resources": list(groups.values())}


def check(terraform, initialized_module=None):
    git = shutil.which("git")
    assert git, "Terraform module installation requires the Git executable"
    work = Path(tempfile.mkdtemp(prefix="ldaps-native-"))
    roots = {}
    for revision in ("legacy", "current"):
        for module in ("DomainServices", "Naming", "ResourceLock"):
            dest = work / revision / "modules" / module
            dest.mkdir(parents=True)
            for src in (REPO / "modules" / module).glob("*.tf"):
                # Use the current provider constraints for both implementations.
                # Differences should reflect LDAPS ownership, not provider majors.
                if revision == "legacy" and module == "DomainServices" and src.name != "version.tf":
                    if src.name == "secure_ldap_key_vault.tf":
                        continue  # Key Vault LDAPS was introduced after the baseline.
                    baseline = src.parent / "tests/fixtures/native-baseline" / (src.name + ".txt")
                    content = baseline.read_text(encoding="utf-8")
                else:
                    content = src.read_text(encoding="utf-8")
                (dest / src.name).write_text(content, encoding="utf-8")
        root = work / revision / "modules/DomainServices"
        roots[revision] = root
        if initialized_module:
            # Reuse downloaded binaries with hard links; sources and lockfiles
            # are separate copies. This avoids duplicating large providers.
            cached = Path(initialized_module)
            shutil.copytree(cached / ".terraform/modules", root / ".terraform/modules")
            shutil.copytree(cached / ".terraform/providers", root / ".terraform/providers", copy_function=os.link)
            shutil.copy2(cached / ".terraform.lock.hcl", root / ".terraform.lock.hcl")
        (root / "offline-provider.tf.json").write_text(json.dumps({"provider": {"azurerm": {
            "features": {}, "subscription_id": SUB, "tenant_id": TENANT, "use_cli": True,
            "resource_provider_registrations": "none"}}}), encoding="utf-8")
    support.fake_cli(work / "fake-cli")
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("ARM_", "AZURE_", "TF_", "TG_"))}
    env.update(CHECKPOINT_DISABLE="1", TF_INPUT="false", TF_IN_AUTOMATION="true",
               ARM_PROVIDER_ENHANCED_VALIDATION_LOCATIONS="false", ARM_PROVIDER_ENHANCED_VALIDATION_RESOURCE_PROVIDERS="false",
               PATH=os.pathsep.join((str(work / "fake-cli"), str(Path(git).parent), os.defpath)),
               GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="core.longpaths", GIT_CONFIG_VALUE_0="true")

    def command(root, *args):
        result = subprocess.run([terraform, *args], cwd=root, env=env, capture_output=True, text=True,
                                encoding="utf-8", errors="replace", timeout=240)
        if result.returncode:
            # Only synthetic data is possible, but keep even that payload out
            # of diagnostic output and reports.
            message = result.stdout + result.stderr
            for version in (1, 2):
                for value in payload(version).values():
                    message = message.replace(value, "<synthetic value redacted>")
            raise RuntimeError(message)
        return result.stdout

    print("Initializing isolated native fixtures (provider/module downloads only).", flush=True)
    for root in roots.values():
        if root == roots["current"] and not initialized_module:
            shutil.copy2(roots["legacy"] / ".terraform.lock.hcl", root / ".terraform.lock.hcl")
        command(root, "init", "-backend=false", "-no-color")
    schemas = json.loads(command(roots["current"], "providers", "schema", "-json"))["provider_schemas"]
    support.RejectProxy.attempts = []
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), support.RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[name] = env[name.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""
    inputs = {"name": "aadds-fixture", "location": "germanywestcentral", "resource_group_name": "rg-fixture-domain",
              "domain_name": "aadds.example.test", "replica_subnet_id": f"/subscriptions/{SUB}/resourceGroups/rg-fixture-domain/providers/Microsoft.Network/virtualNetworks/vnet-fixture/subnets/domain",
              "lock": {"kind": "CanNotDelete", "name": "fixture-domain-lock"}}

    def plan(root, config, version=1, state=None):
        (root / "fixture.auto.tfvars.json").write_text(json.dumps(config), encoding="utf-8")
        if root == roots["current"]:
            # Only the data read is stubbed. Resource code/lifecycle, inputs,
            # source selection, replica set and lock remain the production code.
            (root / "fixture_override.tf.json").write_text(json.dumps({
                "data": {"azurerm_key_vault_secret": {"secure_ldap": {"count": 0}}},
                "locals": {"secure_ldap_key_vault_payload": "${sensitive(" + json.dumps(payload(version)) + ")}"},
            }), encoding="utf-8")
        if state is not None:
            (root / "synthetic.tfstate").write_text(json.dumps(state), encoding="utf-8")
        args = ["plan", "-refresh=false", "-lock=false", "-no-color", "-out=synthetic.tfplan"]
        if state is not None:
            args.append("-state=synthetic.tfstate")
        command(root, *args)
        result = json.loads(command(root, "show", "-json", "synthetic.tfplan"))
        assert not support.RejectProxy.attempts, "A network request was blocked"
        return result

    try:
        direct = {**inputs, "secure_ldap": payload(1)}
        legacy_empty = plan(roots["legacy"], inputs)
        current_empty = plan(roots["current"], inputs)
        assert managed(legacy_empty) == managed(current_empty), "Default managed-resource plan differs from the consumed revision"
        assert legacy_empty["output_changes"] == current_empty["output_changes"], "Existing outputs changed"
        legacy_direct = plan(roots["legacy"], direct)
        current_direct = plan(roots["current"], direct)
        assert managed(legacy_direct) == managed(current_direct), "Direct LDAPS resource plan changed"
        print("PASS native: absent and direct-source plans match the consumed Identity revision.", flush=True)
        state = synthetic_state(legacy_direct, schemas)
        reference = {"key_vault_id": f"/subscriptions/{SUB}/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps",
                     "secret_name": "ldaps-fixture", "secret_version": "1" * 32}
        for label, config, version, updates in (
            ("direct_noop", direct, 1, set()),
            ("adopt_same_key_vault_version", {**inputs, "secure_ldap_key_vault": reference}, 1, set()),
            ("new_secret_version", {**inputs, "secure_ldap_key_vault": {**reference, "secret_version": "2" * 32}}, 2, {DOMAIN_ADDR}),
        ):
            result = plan(roots["current"], config, version, state)
            resources = managed(result)
            assert set(resources) == set(managed(legacy_direct)), "A managed resource was added or removed"
            for address, resource in resources.items():
                change = resource["change"]
                assert change["actions"] == (["update"] if address in updates else ["no-op"]), f"Unexpected actions: {label}/{address}: {change['actions']}"
                assert not change.get("replace_paths"), "Unexpected replacement"
            if updates:
                change = resources[DOMAIN_ADDR]["change"]
                different = {k for k in change["before"] if change["before"].get(k) != change["after"].get(k)}
                assert different == {"secure_ldap"}, "Non-LDAPS domain attributes changed"
                a, b = change["before"]["secure_ldap"][0], change["after"]["secure_ldap"][0]
                assert {k for k in a if a.get(k) != b.get(k)} == {"pfx_certificate", "pfx_certificate_password"}, "Non-certificate LDAPS attributes changed"
            print(f"PASS native {label}: {len(resources)} existing resources; updates={len(updates)}, no replacement.", flush=True)
        print("PASS native: zero outbound plan requests; no apply or real state used.", flush=True)
    finally:
        server.shutdown()
        server.server_close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    parser.add_argument("--initialized-module", help="Optional initialized DomainServices test copy for reusing downloaded providers")
    args = parser.parse_args()
    assert args.terraform, "Terraform is required"
    check(str(Path(args.terraform).resolve()), args.initialized_module)
