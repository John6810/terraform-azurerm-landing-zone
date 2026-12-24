#!/usr/bin/env python3
"""Plan the actual foundation against newly generated synthetic state, offline.

This is not a state migration utility: it accepts no state files, never reads
Platform, and never merges source states. Only committed dummy inputs and a
native creation plan are used to construct an isolated test fixture already
carrying the target prefixes. Provider downloads are allowed at init; subsequent
plans use a rejecting proxy and fake CLI responses, with no refresh or apply.
"""
import argparse
import copy
from datetime import datetime, timedelta, timezone
import http.server
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import uuid

MODULES = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("offline", MODULES / "PaloCluster/tests/check_des_provider.py")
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


def timestamp(value):
    return value.strftime("%Y-%m-%dT%H:%M:%SZ")


def time_attributes(attrs, value):
    attrs.update(id=timestamp(value), rfc3339=timestamp(value), year=value.year,
                 month=value.month, day=value.day, hour=value.hour, minute=value.minute,
                 second=value.second, unix=int(value.timestamp()))


def sdk_zero(kind):
    if isinstance(kind, str):
        return {"string": "", "number": 0, "bool": False}.get(kind)
    return {} if kind[0] in ("map", "object") else []


def fill_sdk(attrs, schema):
    attrs = copy.deepcopy(attrs or {})
    for name, spec in schema.get("attributes", {}).items():
        if attrs.get(name) is None:
            attrs[name] = sdk_zero(spec["type"])
    for name, child in schema.get("block_types", {}).items():
        if child["nesting_mode"] in ("list", "set"):
            attrs[name] = [fill_sdk(v, child["block"]) for v in attrs.get(name) or []]
    return attrs


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--terraform", default=shutil.which("terraform"))
    args = p.parse_args()
    if not args.terraform:
        p.error("Terraform is required")
    fixture = json.loads(Path(__file__).with_name("fixtures").joinpath("platform.json").read_text(encoding="utf-8"))
    inputs = copy.deepcopy(fixture["stack_inputs"])
    inputs["deploy_appliances"] = False
    work = Path(tempfile.mkdtemp(prefix="palo-in-adoption-"))
    for name in ("PaloInStack", "PaloCluster", "KeyVaultStack", "KeyVault", "PrivateEndpoint", "Naming", "ResourceLock", "RoleAssignment", "RbacAssignments", "KeyVault-Key", "DiskEncryptionSet"):
        dest = work / "modules" / name
        dest.mkdir(parents=True)
        for source in MODULES.joinpath(name).glob("*.tf"):
            shutil.copy2(source, dest / source.name)
    root = work / "modules/PaloInStack"
    root.joinpath("offline-provider.tf.json").write_text(json.dumps({"provider": {"azurerm": {
        "features": {}, "subscription_id": fixture["subscription_id"], "tenant_id": fixture["tenant_id"],
        "use_cli": True, "use_msi": False, "resource_provider_registrations": "none"}}}), encoding="utf-8")
    root.joinpath("fixture.auto.tfvars.json").write_text(json.dumps(inputs), encoding="utf-8")
    offline.fake_cli(work / "fake-cli")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    git = shutil.which("git")
    if not git:
        raise RuntimeError("Git is required to initialize the existing Azure/naming dependency")
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", CHECKPOINT_DISABLE="1",
               ARM_PROVIDER_ENHANCED_VALIDATION_LOCATIONS="false", ARM_PROVIDER_ENHANCED_VALIDATION_RESOURCE_PROVIDERS="false",
               PATH=os.pathsep.join((str(work / "fake-cli"), str(Path(git).parent), os.defpath)))
    if os.environ.get("TF_PLUGIN_CACHE_DIR"):
        env["TF_PLUGIN_CACHE_DIR"] = os.environ["TF_PLUGIN_CACHE_DIR"]
    executable = str(Path(args.terraform).resolve())

    def command(args):
        proc = subprocess.run([executable, *args], cwd=root, env=env, capture_output=True,
                              text=True, encoding="utf-8", errors="replace", timeout=180)
        if proc.returncode:
            raise RuntimeError(proc.stdout + proc.stderr)
        return proc.stdout

    print(f"Initializing isolated native fixture: {root}", flush=True)
    command(["init", "-backend=false", "-no-color"])
    selected = json.loads(command(["version", "-json"]))["provider_selections"]
    print(f"Using AzureRM {selected['registry.terraform.io/hashicorp/azurerm']}", flush=True)
    command(["validate", "-no-color"])
    schemas = json.loads(command(["providers", "schema", "-json"]))["provider_schemas"]
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[name] = env[name.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""

    def plan(name):
        root.joinpath(name + ".log").write_text(command(["plan", "-refresh=false", "-no-color", "-out=" + name + ".tfplan"]), encoding="utf-8")
        text = command(["show", "-json", name + ".tfplan"])
        root.joinpath(name + ".json").write_text(text, encoding="utf-8")
        if RejectProxy.attempts:
            raise AssertionError(f"Forbidden requests blocked: {RejectProxy.targets}")
        return json.loads(text)

    try:
        seed = plan("synthetic_creation")
        resources = [r for r in seed["resource_changes"] if r["mode"] == "managed"]
        if len(resources) != 13 or any(r["change"]["actions"] != ["create"] for r in resources):
            raise AssertionError("The seed must be exactly the 13 foundation resources")
        dates = {name: datetime(2026, 10, 22, hour, tzinfo=timezone.utc) for hour, name in enumerate((
            "module.vault", "module.vault.module.kv", "module.vault.module.pe", "module.key", "module.des"))}
        vault_id, des_id, key_uri = fixture["vault_id"], fixture["des_id"], fixture["key_uri"]
        pe_name = "pep-net-prod-gwc-kv-in"
        pe_id = vault_id.split("/providers/")[0] + "/providers/Microsoft.Network/privateEndpoints/" + pe_name
        groups = {}
        for r in resources:
            typ, module = r["type"], r["module_address"]
            schema = schemas[r["provider_name"]]["resource_schemas"][typ]
            attrs = copy.deepcopy(r["change"]["after"])
            if typ == "time_static":
                time_attributes(attrs, dates[module])
            elif typ == "time_offset":
                attrs["base_rfc3339"] = timestamp(dates[module])
                time_attributes(attrs, dates[module].replace(year=2028))
            else:
                attrs = fill_sdk(attrs, schema["block"])
                if "tags" in attrs:
                    component = "vault" if module.startswith("module.vault") else module.removeprefix("module.")
                    attrs["tags"] = {**inputs["tags"], **inputs.get(component, {}).get("tags", {})}
                    attrs["tags"]["CreatedOn"] = (dates[module] + timedelta(hours=1)).strftime("%d-%m-%Y %H:%M")
                if typ == "azurerm_key_vault":
                    attrs.update(id=vault_id, vault_uri="https://kv-net-prod-gwc-in.vault.azure.net/")
                elif typ == "azurerm_private_endpoint":
                    attrs["id"] = pe_id
                    attrs["tags"]["TargetResource"] = vault_id
                    attrs["tags"]["SubresourceType"] = "vault"
                    attrs["private_service_connection"][0].update(private_connection_resource_id=vault_id, private_ip_address="10.0.0.4")
                    attrs["private_dns_zone_group"][0]["id"] = pe_id + "/privateDnsZoneGroups/default"
                elif typ == "azurerm_key_vault_key":
                    attrs.update(id=key_uri + "/" + offline.VERSION, versionless_id=key_uri, version=offline.VERSION)
                elif typ == "azurerm_disk_encryption_set":
                    attrs.update(id=des_id, key_vault_key_id=key_uri, key_vault_key_url=key_uri + "/" + offline.VERSION)
                    attrs["identity"][0].update(principal_id=fixture["des_principal_id"], tenant_id=fixture["tenant_id"])
                elif typ == "azurerm_role_assignment":
                    name = str(uuid.uuid5(uuid.NAMESPACE_URL, r["address"]))
                    attrs.update(name=name, id=vault_id + "/providers/Microsoft.Authorization/roleAssignments/" + name,
                                 role_definition_id="/subscriptions/" + fixture["subscription_id"] + "/providers/Microsoft.Authorization/roleDefinitions/" + str(uuid.uuid5(uuid.NAMESPACE_URL, attrs["role_definition_name"])))
                    if module.startswith("module.des."):
                        attrs["principal_id"] = fixture["des_principal_id"]
                else:
                    raise AssertionError(f"Unexpected foundation resource type: {typ}")
            group = groups.setdefault((module, typ, r["name"]), {"module": module, "mode": "managed", "type": typ,
                "name": r["name"], "provider": 'provider["' + r["provider_name"] + '"]', "instances": []})
            instance = {"schema_version": schema["version"], "attributes": attrs}
            if "index" in r:
                instance["index_key"] = r["index"]
            group["instances"].append(instance)
        state = {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000010", "outputs": {}, "resources": list(groups.values())}
        key_address = 'module.key.azurerm_key_vault_key.rotation_managed["disk"]'
        for label in ("prefixed_foundation_adoption", "after_key_rotation", "past_initial_expiration", "policy_change_after_rotation"):
            current = copy.deepcopy(state)
            desired = copy.deepcopy(inputs)
            if label != "prefixed_foundation_adoption":
                # AzureRM 4.81 Read retains the tracked ID/version but reads
                # expiration from the latest Azure version. Reproduce that
                # post-refresh shape without querying or rotating a real key.
                next(r for r in current["resources"] if r["type"] == "azurerm_key_vault_key")["instances"][0]["attributes"]["expiration_date"] = "2027-02-20T00:00:00Z"
            if label == "past_initial_expiration":
                desired["key"]["expiration_date"] = "2020-01-01T00:00:00Z"
            if label == "policy_change_after_rotation":
                desired["key"]["rotation_policy"] = {"expire_after": "P90D", "notify_before_expiry": "P30D", "automatic": {"time_after_creation": "P45D"}}
            root.joinpath("terraform.tfstate").write_text(json.dumps(current), encoding="utf-8")
            root.joinpath("fixture.auto.tfvars.json").write_text(json.dumps(desired), encoding="utf-8")
            result = plan(label)
            changes = {r["address"]: r["change"] for r in result["resource_changes"] if r["mode"] == "managed"}
            expected_updates = {key_address} if label == "policy_change_after_rotation" else set()
            actual_updates = {a for a, c in changes.items() if c["actions"] != ["no-op"]}
            if changes.keys() != {r["address"] for r in resources} or actual_updates != expected_updates:
                raise AssertionError(f"Unexpected adoption actions in {label}: {[(a, changes[a]['actions']) for a in actual_updates]}")
            if any(c.get("replace_paths") or c["actions"] not in (["no-op"], ["update"]) for c in changes.values()):
                raise AssertionError("Adoption must never replace/delete a foundation resource")
            if label != "prefixed_foundation_adoption" and changes[key_address]["after"]["expiration_date"] != "2027-02-20T00:00:00Z":
                raise AssertionError("A rotated key's observed expiration was reset")
            for a, change in changes.items():
                if ".time_static." in a or ".time_offset." in a:
                    if change["before"] != change["after"]:
                        raise AssertionError("A time anchor changed during adoption")
            print(f"{label}: PASS (13 resources; updates={sorted(actual_updates)})", flush=True)
        print("PASS: four native foundation adoption/rotation cases; no replacements and zero outbound plan requests.")
    finally:
        server.shutdown()
        server.server_close()
        print(f"Synthetic fixture artifacts: {root}")


if __name__ == "__main__":
    main()
