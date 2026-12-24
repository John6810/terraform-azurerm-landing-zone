#!/usr/bin/env python3
"""Native AzAPI plans against newly constructed synthetic state, with no Azure I/O.

No apply, live refresh, real state or credentials are used. On Linux, an
additional import plan reads only a loopback HTTPS fixture with the real AzAPI
provider. No PUT is allowed. This does not reproduce Azure's asynchronous service.
"""
import argparse
import copy
import errno
import http.server
import importlib.util
import json
import os
from pathlib import Path
import shutil
import ssl
import subprocess
import tempfile
import threading
from urllib.parse import urlparse, parse_qs

REPO = Path(__file__).resolve().parents[3]
MODULE = REPO / "modules/SubscriptionFeatures"
SUB = "00000000-0000-0000-0000-000000000000"
KEY = "appgw-network-isolation"
ADDRESS = f'azapi_resource.this["{KEY}"]'
ID = f"/subscriptions/{SUB}/providers/Microsoft.Features/featureProviders/Microsoft.Network/subscriptionFeatureRegistrations/EnableApplicationGatewayNetworkIsolation"
INPUTS = {"subscription_id": SUB, "features": {KEY: {"provider_namespace": "Microsoft.Network", "feature_name": "EnableApplicationGatewayNetworkIsolation"}}}

# Reuse only the existing fake authentication CLI and rejecting proxy.
spec = importlib.util.spec_from_file_location("offline_support", REPO / "scripts/check-waf-native.py")
support = importlib.util.module_from_spec(spec)
spec.loader.exec_module(support)


def cty_type(value):
    if isinstance(value, dict):
        return ["object", {k: cty_type(v) for k, v in value.items()}]
    if isinstance(value, list):
        return ["tuple", [cty_type(v) for v in value]]
    return "bool" if isinstance(value, bool) else "number" if isinstance(value, (int, float)) else "string"


def run(terraform):
    work = Path(tempfile.mkdtemp(prefix="features-native-"))
    root = work / "module"
    root.mkdir()
    for source in MODULE.glob("*.tf"):
        content = source.read_text(encoding="utf-8").replace('"~> 2.10"', '"= 2.13.0"')
        (root / source.name).write_text(content, encoding="utf-8")
    (root / "offline.tf.json").write_text(json.dumps({"provider": {"azapi": {
        "subscription_id": SUB, "tenant_id": "00000000-0000-0000-0000-000000000001", "use_cli": True,
        "use_msi": False, "skip_provider_registration": True, "enable_preflight": False,
        # Avoid the provider's optional remote GET during ModifyPlan. This
        # does not disable the resource's embedded type/body schema validation.
        "ignore_no_op_changes": False,
    }}}), encoding="utf-8")
    def reuse(source, destination):
        try:
            os.link(source, destination)
        except OSError as error:
            if error.errno not in (errno.EXDEV, errno.EPERM):
                raise
            shutil.copy2(source, destination)

    if (MODULE / ".terraform/providers").exists():
        shutil.copytree(MODULE / ".terraform/providers", root / ".terraform/providers", copy_function=reuse)
        shutil.copy2(MODULE / ".terraform.lock.hcl", root / ".terraform.lock.hcl")
    support.fake_cli(work / "fake-cli")
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith(("ARM_", "AZURE_", "TF_", "TG_"))}
    path = [str(work / "fake-cli"), os.defpath]
    if os.name == "nt":
        path.append(str(Path(os.environ["SystemRoot"]) / "System32"))
    env.update(CHECKPOINT_DISABLE="1", TF_INPUT="false", TF_IN_AUTOMATION="true", PATH=os.pathsep.join(path))

    def command(directory, *args, success=True):
        result = subprocess.run([terraform, *args], cwd=directory, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=180)
        if success and result.returncode:
            raise AssertionError(result.stdout + result.stderr)
        return result

    command(root, "init", "-backend=false", "-upgrade", "-no-color")
    command(root, "validate", "-no-color")
    schema = json.loads(command(root, "providers", "schema", "-json").stdout)["provider_schemas"]["registry.terraform.io/azure/azapi"]["resource_schemas"]["azapi_resource"]
    support.RejectProxy.attempts = []
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), support.RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for key in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[key] = env[key.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""

    def plan(label, inputs=INPUTS, state=None, *, directory=root, success=True, destroy=False):
        (directory / "fixture.auto.tfvars.json").write_text(json.dumps(inputs), encoding="utf-8")
        args = ["plan", "-refresh=false", "-lock=false", "-no-color", f"-out={label}.tfplan"]
        if state is not None:
            (directory / "synthetic.tfstate").write_text(json.dumps(state), encoding="utf-8")
            args.append("-state=synthetic.tfstate")
        if destroy:
            args.append("-destroy")
        result = command(directory, *args, success=success)
        assert not support.RejectProxy.attempts, "A forbidden outbound plan request was blocked"
        if not success:
            assert result.returncode != 0, f"{label}: an unsafe plan succeeded"
            return result.stdout + result.stderr
        return json.loads(command(directory, "show", "-json", f"{label}.tfplan").stdout)

    try:
        empty = plan("empty", {"subscription_id": SUB})
        assert not empty.get("resource_changes") and empty["output_changes"]["all_registered"]["after"] is True
        print("PASS native empty: no resources or implicit provider registration.", flush=True)
        seed = plan("create")
        assert len(seed["resource_changes"]) == 1
        resource = seed["resource_changes"][0]
        assert resource["address"] == ADDRESS and resource["change"]["actions"] == ["create"]
        after = resource["change"]["after"]
        assert after["schema_validation_enabled"] is True
        assert after["body"] == {"properties": {"state": "Registered"}}
        assert after["parent_id"] + "/subscriptionFeatureRegistrations/" + after["name"] == ID
        assert seed["output_changes"]["all_registered"]["after_unknown"] is True
        print("PASS native create: official type/schema accepted; readiness remains unknown before the Azure response.", flush=True)

        def synthetic(body_state, observed):
            attrs = copy.deepcopy(after)
            attrs.update(id=ID, body={"properties": {"state": body_state}}, output={"properties": {"state": observed}})
            for key, attribute in schema["block"]["attributes"].items():
                if attribute.get("type") == "dynamic" and attrs.get(key) is not None:
                    attrs[key] = {"value": attrs[key], "type": cty_type(attrs[key])}
            return {"version": 4, "terraform_version": "1.12.2", "serial": 1,
                    "lineage": "00000000-0000-0000-0000-000000000027", "outputs": {},
                    "resources": [{"mode": "managed", "type": "azapi_resource", "name": "this",
                                   "provider": 'provider["registry.terraform.io/azure/azapi"]',
                                   "instances": [{"index_key": KEY, "schema_version": schema["version"], "attributes": attrs}]}]}

        for observed in ("NotRegistered", "Registering", "Pending"):
            result = plan("adopt_" + observed, state=synthetic(observed, observed))
            changes = result["resource_changes"]
            assert len(changes) == 1 and changes[0]["address"] == ADDRESS
            change = changes[0]["change"]
            assert change["actions"] == ["update"] and not change.get("replace_paths")
            assert change["after"]["body"] == {"properties": {"state": "Registered"}}
            assert change["after_unknown"]["output"] is True and result["output_changes"]["all_registered"]["after_unknown"] is True
            print(f"PASS native adoption {observed}: in-place update allowed, readiness deferred rather than falsely true.", flush=True)
        for observed in ("Registering", "Pending", "NotRegistered"):
            message = plan("unready_" + observed, state=synthetic("Registered", observed), success=False)
            assert "Feature registration is not confirmed Registered" in message
            print(f"PASS native observed {observed}: desired Registered does not bypass the readiness gate.", flush=True)
        registered = synthetic("Registered", "Registered")
        ready = plan("registered_noop", state=registered)
        assert ready["resource_changes"][0]["change"]["actions"] == ["no-op"]
        assert ready["output_changes"]["feature_states"]["after"] == {KEY: "Registered"}
        assert ready["output_changes"]["feature_ids"]["after"] == {KEY: ID}
        assert ready["output_changes"]["all_registered"]["after"] is True
        print("PASS native Registered: stable second plan, actual state and ID exported.", flush=True)
        for label, inputs, destroy in (("remove_key", {"subscription_id": SUB}, False), ("destroy", INPUTS, True)):
            message = plan(label, inputs, registered, success=False, destroy=destroy)
            assert "prevent_destroy" in message
            print(f"PASS native {label}: deletion prevented.", flush=True)

        forget = work / "forget"
        forget.mkdir()
        shutil.copy2(root / "version.tf", forget / "version.tf")
        shutil.copy2(root / "offline.tf.json", forget / "offline.tf.json")
        (forget / "main.tf").write_text('removed {\n  from = module.subscription_features\n  lifecycle { destroy = false }\n}\n', encoding="utf-8")
        shutil.copytree(root / ".terraform", forget / ".terraform", copy_function=reuse)
        shutil.copy2(root / ".terraform.lock.hcl", forget / ".terraform.lock.hcl")
        forgotten_state = copy.deepcopy(registered)
        forgotten_state["resources"][0]["module"] = "module.subscription_features"
        forgotten = plan("forget_module", {}, forgotten_state, directory=forget)
        assert len(forgotten["resource_changes"]) == 1 and forgotten["resource_changes"][0]["change"]["actions"] == ["forget"]
        print("PASS native abandon: removed module with destroy=false forgets the registration without deletion.", flush=True)

        if os.name != "nt":
            # Linux Go TLS trusts a process-local SSL_CERT_FILE. Do not install
            # a certificate into system trust or weaken transport verification.
            openssl = shutil.which("openssl")
            assert openssl, "OpenSSL is required for the loopback-only CI import fixture"
            cert, key = work / "loopback.crt", work / "loopback.key"
            subprocess.run([openssl, "req", "-x509", "-nodes", "-newkey", "rsa:2048", "-keyout", str(key),
                            "-out", str(cert), "-days", "1", "-subj", "/CN=localhost",
                            "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1"], check=True, capture_output=True)
            requests = []

            class Fixture(http.server.BaseHTTPRequestHandler):
                def do_GET(self):
                    parsed = urlparse(self.path)
                    requests.append((self.command, parsed.path))
                    if parsed.path != ID or parse_qs(parsed.query) != {"api-version": ["2021-07-01"]}:
                        self.send_error(400, "Unexpected fixture request")
                        return
                    payload = json.dumps({"id": ID, "name": INPUTS["features"][KEY]["feature_name"],
                                          "type": "Microsoft.Features/featureProviders/subscriptionFeatureRegistrations",
                                          "properties": {"state": "NotRegistered", "approvalType": "AutoApproval"}}).encode()
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(payload)))
                    self.end_headers()
                    self.wfile.write(payload)

                def reject_write(self):
                    requests.append((self.command, self.path))
                    self.send_error(405, "Writes are forbidden in the import fixture")

                do_PUT = do_POST = do_DELETE = do_PATCH = reject_write

                def log_message(self, *_):
                    pass  # Never log headers or synthetic authorization tokens.

            fixture = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
            tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            tls.load_cert_chain(cert, key)
            fixture.socket = tls.wrap_socket(fixture.socket, server_side=True)
            threading.Thread(target=fixture.serve_forever, daemon=True).start()
            try:
                env["SSL_CERT_FILE"] = str(cert)
                env["NO_PROXY"] = env["no_proxy"] = "127.0.0.1,localhost"
                config = json.loads((root / "offline.tf.json").read_text(encoding="utf-8"))
                config["provider"]["azapi"].update(ignore_no_op_changes=True, endpoint=[{
                    "resource_manager_endpoint": f"https://127.0.0.1:{fixture.server_port}",
                    "resource_manager_audience": "https://management.azure.com/",
                    "active_directory_authority_host": "https://login.microsoftonline.com/",
                }])
                (root / "offline.tf.json").write_text(json.dumps(config), encoding="utf-8")
                (root / "import.tf").write_text(f'import {{\n  to = {ADDRESS}\n  id = "{ID}?api-version=2021-07-01"\n}}\n', encoding="utf-8")
                imported = plan("import_not_registered")
                change = imported["resource_changes"][0]["change"]
                assert len(imported["resource_changes"]) == 1 and change["actions"] == ["update"]
                assert change.get("importing") and not change.get("replace_paths")
                assert change["before"]["id"] == ID and change["after"]["id"] == ID
                assert change["after"]["body"] == {"properties": {"state": "Registered"}}
                assert change["after_unknown"]["output"] is True and imported["output_changes"]["all_registered"]["after_unknown"] is True
                assert requests and all(method == "GET" and path == ID for method, path in requests)
                print(f"PASS native actual import protocol: {len(requests)} loopback GETs; NotRegistered adoption plans one update, readiness deferred; no writes/provider registration.", flush=True)
            finally:
                fixture.shutdown()
                fixture.server_close()
        else:
            print("NOTE: loopback HTTPS import runs in Linux CI; Windows uses synthetic imported-state planning without changing system TLS trust.", flush=True)
        print("PASS native: zero external/Azure requests; no apply, live refresh or consumer state used.", flush=True)
    finally:
        server.shutdown()
        server.server_close()
        print(f"Synthetic native fixtures: {work}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    args = parser.parse_args()
    assert args.terraform, "Terraform is required"
    run(str(Path(args.terraform).resolve()))
