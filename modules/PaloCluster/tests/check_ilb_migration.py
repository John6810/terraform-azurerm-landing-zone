#!/usr/bin/env python3
"""Native offline ILB move test using actual mock-plan settings and moved blocks.

Build a new synthetic legacy state (including lock and NIC associations), then
plan the module's four declared moves. No existing state, refresh or apply.
Provider downloads occur during init; all subsequent network requests are denied.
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

spec = importlib.util.spec_from_file_location("offline", Path(__file__).with_name("check_des_provider.py"))
offline = importlib.util.module_from_spec(spec)
spec.loader.exec_module(offline)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    args = parser.parse_args()
    if not args.terraform:
        parser.error("Terraform is required")
    module = Path(__file__).resolve().parents[1]
    events = [json.loads(line) for line in args.log.read_text(encoding="utf-8-sig").splitlines() if line.strip()]
    summary = next(e["test_summary"] for e in reversed(events) if e.get("type") == "test_summary")
    if summary["status"] != "pass":
        raise AssertionError(summary)
    model = next(e["test_plan"] for e in events if e.get("type") == "test_plan" and e.get("@testrun") == "legacy_internal")
    planned = {r["address"]: r["change"]["after"] for r in model["resource_changes"]}
    moves = re.findall(r"moved\s*\{\s*from\s*=\s*(\S+)\s+to\s*=\s*(\S+)\s*\}", module.joinpath("main.tf").read_text(encoding="utf-8"))
    expected = {"azurerm_lb.trust", "azurerm_lb_backend_address_pool.trust", "azurerm_lb_probe.trust", "azurerm_lb_rule.ha_ports"}
    if len(moves) != 4 or {a for a, b in moves} != expected or any(b != a + "[0]" for a, b in moves):
        raise AssertionError(f"Unexpected ILB moves: {moves}")
    work = Path(tempfile.mkdtemp(prefix="palo-ilb-migration-"))
    offline.fake_cli(work / "fake-cli")
    (work / "lock").mkdir()
    for file in module.parent.joinpath("ResourceLock").glob("*.tf"):
        shutil.copy2(file, work / "lock" / file.name)
    env = {k: v for k, v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    env.update(TF_INPUT="false", TF_IN_AUTOMATION="true", ARM_PROVIDER_ENHANCED_VALIDATION="false",
               PATH=str(work / "fake-cli") + os.pathsep + os.defpath)
    if os.environ.get("TF_PLUGIN_CACHE_DIR"):
        env["TF_PLUGIN_CACHE_DIR"] = os.environ["TF_PLUGIN_CACHE_DIR"]
    executable = str(Path(args.terraform).resolve())

    def run(command):
        p = subprocess.run([executable, *command], cwd=work, env=env, capture_output=True, text=True,
                           encoding="utf-8", errors="replace", timeout=120)
        if p.returncode:
            raise RuntimeError(p.stdout + p.stderr)
        return p.stdout

    lb = planned["azurerm_lb.trust[0]"]
    pool = planned["azurerm_lb_backend_address_pool.trust[0]"]
    probe = planned["azurerm_lb_probe.trust[0]"]
    rule = planned["azurerm_lb_rule.ha_ports[0]"]
    lock = planned['module.ilb_lock.azurerm_management_lock.this["ilb"]']
    lbid = f"/subscriptions/{offline.SUBSCRIPTION}/resourceGroups/{lb['resource_group_name']}/providers/Microsoft.Network/loadBalancers/{lb['name']}"
    poolid, probeid = lbid + "/backendAddressPools/" + pool["name"], lbid + "/probes/" + probe["name"]
    front = {k: lb["frontend_ip_configuration"][0][k] for k in ("name", "subnet_id", "private_ip_address", "private_ip_address_allocation")}
    nics = {r["index"]: r["change"]["after"]["network_interface_id"] for r in model["resource_changes"]
            if r["type"] == "azurerm_network_interface_backend_address_pool_association" and r["name"] == "trust"}
    config = {
        "terraform": {"required_providers": {"azurerm": {"source": "hashicorp/azurerm", "version": "= 4.80.0"}}},
        "provider": {"azurerm": {"features": {}, "subscription_id": offline.SUBSCRIPTION,
                                  "use_cli": True, "use_msi": False, "resource_provider_registrations": "none"}},
        "resource": {
            "azurerm_lb": {"trust": {**{k: lb[k] for k in ("name", "location", "resource_group_name", "sku")},
                                      "frontend_ip_configuration": [front], "tags": {"Fixture": "legacy"}}},
            "azurerm_lb_backend_address_pool": {"trust": {"name": pool["name"], "loadbalancer_id": "${azurerm_lb.trust.id}"}},
            "azurerm_lb_probe": {"trust": {**{k: probe[k] for k in ("name", "protocol", "port", "interval_in_seconds", "probe_threshold")},
                                            "loadbalancer_id": "${azurerm_lb.trust.id}"}},
            "azurerm_lb_rule": {"ha_ports": {**{k: rule[k] for k in ("name", "protocol", "frontend_port", "backend_port", "frontend_ip_configuration_name", "floating_ip_enabled")},
                                             "loadbalancer_id": "${azurerm_lb.trust.id}",
                                             "backend_address_pool_ids": ["${azurerm_lb_backend_address_pool.trust.id}"],
                                             "probe_id": "${azurerm_lb_probe.trust.id}"}},
            "azurerm_network_interface_backend_address_pool_association": {"trust": {
                "for_each": nics, "network_interface_id": "${each.value}", "ip_configuration_name": "ipconfig-trust",
                "backend_address_pool_id": "${azurerm_lb_backend_address_pool.trust.id}"}},
        },
        "module": {"ilb_lock": {"source": "./lock", "locks": {"ilb": {
            "scope": "${azurerm_lb.trust.id}", **{k: lock[k] for k in ("name", "lock_level", "notes")}}}}},
        "output": {"ilb_id": {"value": "${azurerm_lb.trust.id}"},
                   "ilb_frontend_ip": {"value": "${azurerm_lb.trust.frontend_ip_configuration[0].private_ip_address}"},
                   "ilb_backend_pool_id": {"value": "${azurerm_lb_backend_address_pool.trust.id}"},
                   "ilb_lock_ids": {"value": "${module.ilb_lock.ids}"}},
    }
    (work / "main.tf.json").write_text(json.dumps(config), encoding="utf-8")
    run(["init", "-backend=false", "-no-color"])
    schema = json.loads(run(["providers", "schema", "-json"]))["provider_schemas"]["registry.terraform.io/hashicorp/azurerm"]["resource_schemas"]
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), offline.RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for key in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[key] = env[key.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""

    def plan(name):
        (work / (name + ".log")).write_text(run(["plan", "-refresh=false", "-no-color", "-out=" + name + ".tfplan"]), encoding="utf-8")
        text = run(["show", "-json", name + ".tfplan"])
        (work / (name + ".json")).write_text(text, encoding="utf-8")
        return json.loads(text)

    def fill(value, block):
        value = copy.deepcopy(value or {})
        for key, attr in block.get("attributes", {}).items():
            if value.get(key) is None:
                t = attr["type"]
                value[key] = {"string": "", "bool": False, "number": 0}[t] if isinstance(t, str) else ({} if t[0] == "map" else [])
        for key, child in block.get("block_types", {}).items():
            if child["nesting_mode"] in ("list", "set"):
                value[key] = [fill(v, child["block"]) for v in value.get(key, [])]
        return value

    try:
        initial = plan("synthetic_creation")
        grouped = {}
        for resource in initial["resource_changes"]:
            typ, name = resource["type"], resource["name"]
            attrs = fill(resource["change"]["after"], schema[typ]["block"])
            if typ == "azurerm_lb":
                attrs.update(id=lbid, private_ip_address=front["private_ip_address"], private_ip_addresses=[front["private_ip_address"]], subnet_id=front["subnet_id"])
                attrs["frontend_ip_configuration"][0]["id"] = lbid + "/frontendIPConfigurations/" + front["name"]
            elif typ == "azurerm_lb_backend_address_pool":
                attrs.update(id=poolid, loadbalancer_id=lbid)
            elif typ == "azurerm_lb_probe":
                attrs.update(id=probeid, loadbalancer_id=lbid)
            elif typ == "azurerm_lb_rule":
                attrs.update(id=lbid + "/loadBalancingRules/" + rule["name"], loadbalancer_id=lbid,
                             backend_address_pool_ids=[poolid], probe_id=probeid,
                             frontend_ip_configuration_id=lbid + "/frontendIPConfigurations/" + front["name"])
            elif typ == "azurerm_management_lock":
                attrs.update(id=lbid + "/providers/Microsoft.Authorization/locks/" + lock["name"], scope=lbid)
            else:
                attrs.update(id=attrs["network_interface_id"] + "/ipConfigurations/ipconfig-trust|" + poolid, backend_address_pool_id=poolid)
            groupkey = (resource.get("module_address"), typ, name)
            group = grouped.setdefault(groupkey, {"mode": "managed", "type": typ, "name": name,
                "provider": 'provider["registry.terraform.io/hashicorp/azurerm"]', "instances": []})
            if groupkey[0]:
                group["module"] = groupkey[0]
            instance = {"schema_version": schema[typ]["version"], "attributes": attrs}
            if "index" in resource:
                instance["index_key"] = resource["index"]
            group["instances"].append(instance)
        state = {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000008", "outputs": {}, "resources": list(grouped.values())}
        (work / "terraform.tfstate").write_text(json.dumps(state), encoding="utf-8")
        baseline = plan("legacy_baseline")
        if any(r["change"]["actions"] != ["no-op"] for r in baseline["resource_changes"]):
            raise AssertionError("Synthetic legacy state is not stable; inspect legacy_baseline.json")
        state["outputs"] = baseline["planned_values"]["outputs"]
        (work / "terraform.tfstate").write_text(json.dumps(state), encoding="utf-8")
        encoded = json.dumps(config)
        for old, new in moves:
            encoded = encoded.replace(old + ".", new + ".")
        current = json.loads(encoded)
        for old, new in moves:
            typ, name = old.split(".")
            current["resource"][typ][name]["count"] = 1
        current["moved"] = [{"from": old, "to": new} for old, new in moves]
        (work / "main.tf.json").write_text(json.dumps(current), encoding="utf-8")
        migrated = plan("declared_moves")
        actual = {r.get("previous_address"): r["address"] for r in migrated["resource_changes"] if r.get("previous_address")}
        if actual != dict(moves) or any(r["change"]["actions"] != ["no-op"] for r in migrated["resource_changes"]):
            raise AssertionError("Moves must retain all ILB resources, lock and associations without any action")
        if any(o["actions"] != ["no-op"] for o in migrated["output_changes"].values()):
            raise AssertionError("Legacy ILB outputs changed")
        if offline.RejectProxy.attempts:
            raise AssertionError("A forbidden outbound request was attempted")
        print("PASS: four declared moves; all seven objects and four outputs unchanged; zero outbound plan requests.")
    finally:
        server.shutdown()
        server.server_close()
        print(f"Synthetic migration artifacts: {work}")


if __name__ == "__main__":
    main()
