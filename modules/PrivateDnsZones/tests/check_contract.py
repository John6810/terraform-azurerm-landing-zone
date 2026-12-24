#!/usr/bin/env python3
"""Compare offline plans and simulated state transitions; never access Azure.

Run after terraform init -backend=false. All test providers are mocked. The
test apply creates only ephemeral mock state managed by terraform test.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

MODULE = Path(__file__).resolve().parents[1]
AZURERM = "registry.terraform.io/hashicorp/azurerm"
ADDITIONAL = 'azapi_resource.additional_virtual_network_link["azure_key_vault/nva"]'
SHARED_LINK = 'module.virtual_network_links["shared"].azapi_resource.private_dns_zone_network_link'
SHARED = f'module.private_dns_zones.module.avm_res_network_privatednszone["azure_key_vault"].{SHARED_LINK}'
PARTITIONED_ZONES = {
    "azure_event_hubs_partitioned": "privatelink.eventhubs.azure.net",
    "azure_service_bus_partitioned": "privatelink.servicebus.azure.net",
}


def managed(plan):
    return {r["address"]: r for r in plan["resource_changes"] if r["mode"] == "managed"}


def check_catalogue_upgrade(legacy, plan):
    resources = managed(plan)
    added = set()
    shared_properties = resources[SHARED]["change"]["after"]["body"]["properties"]
    for key, dns_name in PARTITIONED_ZONES.items():
        owner = f'module.private_dns_zones.module.avm_res_network_privatednszone["{key}"]'
        zone = f"{owner}.azapi_resource.private_dns_zone"
        link = f"{owner}.{SHARED_LINK}"
        added.update((zone, link, f"{owner}.time_sleep.wait_for_resource_destroy"))
        assert resources[zone]["change"]["after"]["name"] == dns_name, f"{key}: wrong DNS zone"
        shared = resources[link]["change"]["after"]
        assert shared["name"] == f"vnet_link-{key}-shared" and shared["body"]["properties"] == shared_properties, link

    assert resources.keys() - legacy.keys() == added, "Unexpected additions in the catalogue upgrade"
    for address in legacy:
        assert address in resources and resources[address]["change"]["actions"] == ["no-op"], f"Upgrade changed {address}"
    for address in added:
        assert resources[address]["change"]["actions"] == ["create"], f"Expected creation of {address}"

    outputs = plan["output_changes"]
    assert set(outputs) == {"resource_group_name", "private_dns_zone_resource_ids"}
    assert outputs["resource_group_name"]["actions"] == ["no-op"], "Upgrade changed the resource group output"
    ids = outputs["private_dns_zone_resource_ids"]
    assert ids["actions"] == ["update"] and ids["before"] == ids["after"], "Upgrade changed existing zone IDs"
    assert ids["after_unknown"] == dict.fromkeys(PARTITIONED_ZONES, True), "Unexpected new zone ID keys"
    print(f"PASS AVM upgrade: {len(legacy)} resources unchanged; two zones, two Shared links and two local delays added.")


def check(plans):
    legacy = managed(plans["legacy_plan"])
    zones = [r for r in legacy.values() if r["change"]["after"].get("type") == "Microsoft.Network/privateDnsZones@2024-06-01"]
    assert len(zones) > 1, "Legacy fixture must exercise the complete AVM catalog"
    expected = {"time_static.time"}
    destroy_delays = set()
    for zone in zones:
        owner = zone["module_address"]
        expected.add(f"{owner}.azapi_resource.private_dns_zone")
        expected.add(f"{owner}.{SHARED_LINK}")
        # AVM 0.6.0 adds this local delay in each zone module for lock removal.
        destroy_delays.add(f"{owner}.time_sleep.wait_for_resource_destroy")
    missing = expected - legacy.keys()
    unexpected = legacy.keys() - expected - destroy_delays
    assert not (missing or unexpected), f"Legacy plan addresses: missing={sorted(missing)}, unexpected={sorted(unexpected)}"
    upgrade = plans["upgrade_catalogue"]
    check_catalogue_upgrade(legacy, upgrade)
    default = managed(plans["default_plan"])
    assert default.keys() == managed(upgrade).keys(), "Fresh and upgraded catalogues have different addresses"
    for address, resource in legacy.items():
        assert default[address] == resource, f"Default plan changed the legacy resource {address}"
    for name in ("explicit_empty_plan", "explicit_null_plan"):
        assert managed(plans[name]) == default, f"{name}: default resource plan changed"
        assert plans[name]["output_changes"] == plans["default_plan"]["output_changes"], f"{name}: default outputs changed"
    print(f"PASS default/empty/null: identical plans and outputs; all {len(zones)} legacy zones and links preserved.")

    current = managed(plans["existing_noop"])
    assert set(current) == set(default)
    assert all(r["change"]["actions"] == ["no-op"] for r in current.values()), "Existing mock state must be unchanged"
    shared = current[SHARED]["change"]["after"]
    assert shared["name"] == "vnet_link-azure_key_vault-shared"
    assert shared["body"]["properties"]["resolutionPolicy"] == "NxDomainRedirect"
    assert shared["body"]["properties"]["registrationEnabled"] is False

    for name, address in (
        ("add_key_vault_nva_only", ADDITIONAL),
        ("expanded_zone_output_key", 'azapi_resource.additional_virtual_network_link["azure_static_web_apps_partitioned_1/nva"]'),
    ):
        resources = managed(plans[name])
        assert set(resources) - set(current) == {address}, f"{name}: expected exactly one additional link"
        assert set(current) <= set(resources), f"{name}: an existing resource disappeared"
        for old_address, old_resource in current.items():
            change = resources[old_address]["change"]
            assert change["actions"] == ["no-op"], f"{name}: existing resource changed: {old_address}"
            assert change["after"] == old_resource["change"]["after"], f"{name}: existing values changed"
        assert resources[address]["change"]["actions"] == ["create"]
        for output in plans[name]["output_changes"].values():
            assert output["actions"] == ["no-op"], f"{name}: existing output changed"
        print(f"PASS {name}: exactly one link creation; {len(current)} existing resources unchanged, including Shared name/policy.")

    unknown = managed(plans["unknown_zone_and_vnet_ids"])["module.test." + ADDITIONAL]
    assert unknown["change"]["actions"] == ["create"]
    assert unknown["change"]["after_unknown"]["parent_id"] is True, "Zone ID must remain genuinely unknown"
    assert unknown["change"]["after_unknown"]["body"]["properties"]["virtualNetwork"]["id"] is True, "VNet ID must remain genuinely unknown"
    print("PASS unknown IDs: stable for_each address with unknown AVM zone and VNet IDs.")


def check_log(log):
    events = [json.loads(line) for line in log.read_text(encoding="utf-8-sig").splitlines() if line.startswith("{")]
    reported = set()
    for event in events:
        diagnostic = event.get("diagnostic", {})
        if diagnostic.get("severity") == "error":
            message = (diagnostic.get("summary"), diagnostic.get("detail", ""))
            if message not in reported:
                print(*message)
                reported.add(message)
    summary = next((e["test_summary"] for e in reversed(events) if "test_summary" in e), None)
    assert summary and summary["status"] == "pass" and summary["passed"] == 22, f"Expected 22 passing scenarios: {summary}; log: {log}"
    plans = {e["@testrun"]: e["test_plan"] for e in events if "test_plan" in e}
    check(plans)
    print(f"PASS PrivateDnsZones: 22 mocked scenarios and full-plan comparison. Log: {log}")


def selected_providers(terraform, directory, env):
    info = json.loads(subprocess.check_output([terraform, "version", "-json"], cwd=directory, env=env))
    providers = info["provider_selections"]
    print(f"Testing PrivateDnsZones with AzureRM {providers[AZURERM]}", flush=True)
    return providers


def run_contract(terraform, directory, cli_env):
    log = Path(tempfile.mkdtemp(prefix="private-dns-links-")) / "mock.jsonl"
    env = {k: v for k, v in cli_env.items() if not k.upper().startswith(("ARM_", "AZURE_", "TF_", "TG_"))}
    for key in ("TF_DATA_DIR", "TF_CLI_CONFIG_FILE", "TF_PLUGIN_CACHE_DIR"):
        if key in cli_env:
            env[key] = cli_env[key]
    env.update(PATH=os.defpath, CHECKPOINT_DISABLE="1", TF_IN_AUTOMATION="1")
    with log.open("w", encoding="utf-8") as stream:
        result = subprocess.run([terraform, "test", "-json", "-verbose"], cwd=directory,
                                env=env, stdout=stream, stderr=subprocess.STDOUT)
    if result.returncode:
        print(f"Terraform test failed; complete log: {log}")
    check_log(log)
    result.check_returncode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    parser.add_argument("--mock-log", type=Path, help="Inspect an already-generated local test log")
    args = parser.parse_args()
    if args.mock_log:
        check_log(args.mock_log)
        return
    if not args.terraform:
        parser.error("terraform must be installed")
    terraform = str(Path(args.terraform).resolve())
    # The runner chooses its own CLI arguments and workspace. Keep the caller's
    # initialized data directory and installation settings for the first major.
    env = {k: v for k, v in os.environ.items()
           if not k.upper().startswith("TF_CLI_ARGS") and k.upper() != "TF_WORKSPACE"}
    source_data = (MODULE / env.get("TF_DATA_DIR", ".terraform")).resolve()
    env["TF_DATA_DIR"] = str(source_data)
    for key in ("TF_CLI_CONFIG_FILE", "TF_PLUGIN_CACHE_DIR"):
        if env.get(key):
            env[key] = str((MODULE / env[key]).resolve())
    providers = selected_providers(terraform, MODULE, env)
    current = int(providers[AZURERM].split(".")[0])
    assert current in (4, 5), f"Unexpected AzureRM major: {current}"
    run_contract(terraform, MODULE, env)

    other = 5 if current == 4 else 4
    with tempfile.TemporaryDirectory(prefix="dns-major-") as tmp:
        directory = Path(tmp)
        for pattern in ("*.tf", "tests/*.tftest.hcl", "tests/fixtures/*/*.tf"):
            for path in MODULE.glob(pattern):
                dest = directory / path.relative_to(MODULE)
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, dest)
        # Reuse the initialized module sources so both majors exercise the same AVMs.
        scratch_data = directory / ".terraform"
        scratch_env = {**env, "TF_DATA_DIR": str(scratch_data)}
        shutil.copytree(source_data / "modules", scratch_data / "modules", ignore=shutil.ignore_patterns(".git"))
        # Terraform records installed module paths relative to the original
        # working directory or as absolute paths when using an external data dir.
        if source_data != MODULE / ".terraform":
            manifest = scratch_data / "modules/modules.json"
            installed = json.loads(manifest.read_text(encoding="utf-8"))
            for module in installed["Modules"]:
                path = (MODULE / module["Dir"]).resolve()
                if path.is_relative_to(source_data / "modules"):
                    module["Dir"] = (Path(".terraform/modules") / path.relative_to(source_data / "modules")).as_posix()
            manifest.write_text(json.dumps(installed), encoding="utf-8")
        # Change only AzureRM in the test caller. The module keeps its real constraint.
        requirements = {
            source.rsplit("/", 1)[-1]: {"source": source, "version": f"~> {other}.0" if source == AZURERM else version}
            for source, version in providers.items()
        }
        override = directory / "tests/fixtures/unknown_ids/major_override.tf.json"
        override.write_text(json.dumps({"terraform": {"required_providers": requirements}}), encoding="utf-8")
        subprocess.run([terraform, "init", "-get=false", "-backend=false", "-input=false"],
                       cwd=directory, env=scratch_env, check=True)
        resolved = selected_providers(terraform, directory, scratch_env)
        assert int(resolved[AZURERM].split(".")[0]) == other, f"Expected AzureRM {other}.x"
        assert resolved == {**providers, AZURERM: resolved[AZURERM]}, "Another provider version changed"
        subprocess.run([terraform, "validate"], cwd=directory, env=scratch_env, check=True)
        run_contract(terraform, directory, scratch_env)


if __name__ == "__main__":
    main()
