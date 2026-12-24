#!/usr/bin/env python3
"""Test the actual VM extension flag/lifecycle with native AzureRM, entirely offline.

Read literal VM lifecycle settings from vmseries.tf; test drift in two synthetic
VM states while their image versions differ from configuration. Provider init
may download packages. Plans use fake CLI responses and a rejecting proxy, with
no refresh, apply, real Azure CLI, backend or consumer state access.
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

helper_spec = importlib.util.spec_from_file_location("offline_provider", Path(__file__).with_name("check_des_provider.py"))
helper = importlib.util.module_from_spec(helper_spec)
helper_spec.loader.exec_module(helper)
RejectProxy, SUBSCRIPTION, TENANT, fake_cli = helper.RejectProxy, helper.SUBSCRIPTION, helper.TENANT, helper.fake_cli


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    args = parser.parse_args()
    if not args.terraform:
        parser.error("Terraform is required")
    executable = str(Path(args.terraform).resolve())
    source = Path(__file__).resolve().parents[1].joinpath("vmseries.tf").read_text(encoding="utf-8")
    vm_source = source.split('resource "azurerm_linux_virtual_machine" "this" {', 1)[1]
    # This resource's lifecycle is a literal block, not a generated expression.
    lifecycle_text = re.search(r"lifecycle\s*\{([^{}]+)\}", vm_source).group(1)
    lifecycle_text = re.sub(r"#[^\n]*", "", lifecycle_text)
    ignored = re.search(r"ignore_changes\s*=\s*\[([^]]*)\]", lifecycle_text).group(1)
    lifecycle = {"ignore_changes": [v.strip() for v in ignored.split(",") if v.strip()],
                 "prevent_destroy": re.search(r"prevent_destroy\s*=\s*(true|false)", lifecycle_text).group(1) == "true"}
    if not lifecycle["prevent_destroy"]:
        raise AssertionError("VM destroy protection must remain enabled")

    def literal(name):
        value = re.search(rf"(?m)^\s*{name}\s*=\s*(true|false|\"[^\"]+\")", vm_source).group(1)
        return json.loads(value)

    contract = {name: literal(name) for name in (
        "allow_extension_operations", "provision_vm_agent", "patch_mode", "patch_assessment_mode")}
    if contract != {"allow_extension_operations": False, "provision_vm_agent": True,
                    "patch_mode": "ImageDefault", "patch_assessment_mode": "ImageDefault"}:
        raise AssertionError(f"Unexpected VM provisioning contract: {contract}")

    work = Path(tempfile.mkdtemp(prefix="palo-extension-guard-"))
    fake_cli(work / "fake-cli")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", ARM_PROVIDER_ENHANCED_VALIDATION="false",
               PATH=str(work / "fake-cli") + os.pathsep + os.defpath)
    if os.environ.get("TF_PLUGIN_CACHE_DIR"):
        env["TF_PLUGIN_CACHE_DIR"] = os.environ["TF_PLUGIN_CACHE_DIR"]
    vm = {**contract, "for_each": {"fw-01": "fw-01", "fw-02": "fw-02"},
          "name": "${each.key}", "resource_group_name": "rg-offline-test",
          "location": "germanywestcentral", "size": "Standard_DS4_v3",
          "admin_username": "panadmin", "admin_password": "Offline-Test-Password-42!",
          "disable_password_authentication": False, "encryption_at_host_enabled": True,
          "network_interface_ids": [f"/subscriptions/{SUBSCRIPTION}/resourceGroups/rg-offline-test/providers/Microsoft.Network/networkInterfaces/${{each.key}}-{name}" for name in ("mgmt", "untrust", "trust")],
          "os_disk": [{"caching": "ReadWrite", "storage_account_type": "Premium_LRS", "disk_size_gb": 80,
                       "disk_encryption_set_id": f"/subscriptions/{SUBSCRIPTION}/resourceGroups/rg-offline-test/providers/Microsoft.Compute/diskEncryptionSets/des-test"}],
          "source_image_reference": [{"publisher": "paloaltonetworks", "offer": "vmseries-flex", "sku": "byol", "version": "11.1.607"}],
          "identity": [{"type": "SystemAssigned"}], "tags": {}, "lifecycle": lifecycle}
    config = {"terraform": {"required_providers": {"azurerm": {"source": "hashicorp/azurerm", "version": "= 4.80.0"}}},
              "provider": {"azurerm": {"features": {}, "subscription_id": SUBSCRIPTION,
                                       "use_cli": True, "use_msi": False, "resource_provider_registrations": "none"}},
              "resource": {"azurerm_linux_virtual_machine": {"this": vm}}}

    def run(arguments):
        return subprocess.run([executable, *arguments], cwd=work, env=env, capture_output=True,
                              text=True, encoding="utf-8", errors="replace", timeout=120)

    (work / "main.tf.json").write_text(json.dumps(config), encoding="utf-8")
    init = run(["init", "-backend=false", "-no-color"])
    if init.returncode:
        raise RuntimeError(init.stdout + init.stderr)
    schema_result = run(["providers", "schema", "-json"])
    if schema_result.returncode:
        raise RuntimeError(schema_result.stderr)
    attributes = json.loads(schema_result.stdout)["provider_schemas"]["registry.terraform.io/hashicorp/azurerm"]["resource_schemas"]["azurerm_linux_virtual_machine"]["block"]["attributes"]
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[name] = env[name.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""
    try:
        for name, drift, old_ignore, actions in (
            ("correct_remote_drift", True, False, ["update"]),
            ("already_disabled", False, False, ["no-op"]),
            ("old_ignore_masks_drift", True, True, ["no-op"]),
        ):
            vm["lifecycle"] = copy.deepcopy(lifecycle)
            if old_ignore:
                vm["lifecycle"]["ignore_changes"].append("allow_extension_operations")
            (work / "main.tf.json").write_text(json.dumps(config), encoding="utf-8")
            instances = []
            for key in ("fw-01", "fw-02"):
                attrs = json.loads(json.dumps({k: v for k, v in vm.items() if k not in ("for_each", "lifecycle")}).replace("${each.key}", key))
                # Legacy SDK states retain zero values for absent scalar fields;
                # omitting them would create artificial null-to-zero updates.
                for attribute, definition in attributes.items():
                    value_type = definition["type"]
                    if isinstance(value_type, str):
                        attrs.setdefault(attribute, {"string": "", "number": 0, "bool": False}[value_type])
                    elif value_type[0] in ("list", "set", "map"):
                        attrs.setdefault(attribute, {} if value_type[0] == "map" else [])
                attrs.update(id=f"/subscriptions/{SUBSCRIPTION}/resourceGroups/rg-offline-test/providers/Microsoft.Compute/virtualMachines/{key}",
                             allow_extension_operations=drift, computer_name=key, priority="Regular",
                             platform_fault_domain=-1, max_bid_price=-1, extensions_time_budget="PT1H30M",
                             bypass_platform_safety_checks_on_user_schedule_enabled=False)
                # Match the SDK's refreshed representation of optional fields,
                # avoiding synthetic null/empty diffs unrelated to extensions.
                attrs["os_disk"][0].update(write_accelerator_enabled=False, secure_vm_disk_encryption_set_id="",
                                          security_encryption_type="", name=f"osdisk-{key}",
                                          id=f"/subscriptions/{SUBSCRIPTION}/resourceGroups/rg-offline-test/providers/Microsoft.Compute/disks/osdisk-{key}")
                attrs.update(private_ip_addresses=["192.0.2.10"], public_ip_addresses=[])
                attrs["source_image_reference"][0]["version"] = "11.1.0"
                attrs["identity"][0].update(principal_id="00000000-0000-0000-0000-000000000003", tenant_id=TENANT, identity_ids=[])
                instances.append({"index_key": key, "schema_version": 0, "attributes": attrs,
                                  "sensitive_attributes": [[{"type": "get_attr", "value": attribute}]
                                                           for attribute, definition in attributes.items() if definition.get("sensitive")]})
            state = {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000004", "outputs": {},
                     "resources": [{"mode": "managed", "type": "azurerm_linux_virtual_machine", "name": "this",
                                    "provider": 'provider["registry.terraform.io/hashicorp/azurerm"]', "instances": instances}]}
            (work / "terraform.tfstate").write_text(json.dumps(state), encoding="utf-8")
            result = run(["plan", "-refresh=false", "-no-color", "-out=" + name + ".tfplan"])
            (work / (name + ".log")).write_text(result.stdout + result.stderr, encoding="utf-8")
            if result.returncode:
                raise RuntimeError(result.stdout + result.stderr)
            shown = run(["show", "-json", name + ".tfplan"])
            if shown.returncode:
                raise RuntimeError(shown.stderr)
            (work / (name + ".json")).write_text(shown.stdout, encoding="utf-8")
            changes = json.loads(shown.stdout)["resource_changes"]
            if {r["address"] for r in changes} != {f'azurerm_linux_virtual_machine.this["{k}"]' for k in ("fw-01", "fw-02")}:
                raise AssertionError("Unexpected resource addresses")
            for resource in changes:
                change = resource["change"]
                if change["actions"] != actions or change.get("replace_paths"):
                    raise AssertionError(f"Unexpected actions in {name}: {change['actions']}; expected {actions}; replacement paths {change.get('replace_paths')}")
                before, after = change["before"], change["after"]
                differences = [k for k in before.keys() | after.keys() if before.get(k) != after.get(k)]
                if differences != (["allow_extension_operations"] if actions == ["update"] else []):
                    raise AssertionError(f"Unexpected attribute changes: {differences}")
                if actions == ["update"] and after["allow_extension_operations"] is not False:
                    raise AssertionError("Drift must be corrected to false")
            print(f"{name}: PASS (both VMs {actions}; image drift ignored, no replacement)", flush=True)
        if RejectProxy.attempts:
            raise AssertionError(f"Provider attempted {RejectProxy.attempts} forbidden network requests")
        print("3 native offline extension checks passed; zero outbound plan requests.")
    finally:
        server.shutdown()
        server.server_close()
        print(f"Synthetic artifacts: {work}")


if __name__ == "__main__":
    main()
