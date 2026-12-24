"""Check rendered Terraform policy and simulate its claim/query contract offline.

Usage: python tests/check_toolbox_policy.py <terraform-test-jsonl>
This is NOT a JWT signature verifier or an APIM policy execution engine. Synthetic
claims model the documented required-claims rules after signature verification.
Native MCP query forwarding and real signed-token rejection need pilot tests.
"""
import copy
import json
from pathlib import Path
import sys
from urllib.parse import parse_qsl, urlencode, urlsplit
import xml.etree.ElementTree as ET

from check_plan_actions import check_diagnostics


TENANT = "00000000-0000-0000-0000-000000000002"
CLIENT = "00000000-0000-0000-0000-000000000004"
MCP_PATH = "/api/projects/example/toolboxes/example/versions/1/mcp"


def accepts_claims(jwt, claims):
    """Interpret the rendered allowlist, never a separately hardcoded allowlist."""
    if claims.get("exp", 0) <= 1000:
        return False
    for claim, path in [("iss", "issuers/issuer"), ("aud", "audiences/audience")]:
        if claims.get(claim) not in [node.text for node in jwt.findall(path)]:
            return False
    for rule in jwt.findall("required-claims/claim"):
        value = claims.get(rule.attrib["name"])
        if value is None:
            return False
        if "separator" in rule.attrib:
            if not isinstance(value, str):
                return False
            values = value.split(rule.attrib["separator"])
        else:
            values = value if isinstance(value, list) else [value]
        matches = [node.text in values for node in rule]
        if not (all(matches) if rule.attrib["match"] == "all" else any(matches)):
            return False
    return True


def check_delegated(xml, version, scopes):
    root = ET.fromstring(xml)
    assert [n.tag for n in root] == ["inbound", "backend", "outbound", "on-error"]
    inbound = root.find("inbound")
    assert [n.tag for n in inbound] == ["validate-jwt", "set-query-parameter", "set-header"]
    jwt = inbound[0]
    assert jwt.attrib == {
        "header-name": "Authorization", "require-scheme": "Bearer",
        "require-expiration-time": "true", "require-signed-tokens": "true",
        "failed-validation-httpcode": "401", "failed-validation-error-message": "Unauthorized",
    }
    v1 = version == "1.0"
    issuer = f"https://sts.windows.net/{TENANT}/" if v1 else f"https://login.microsoftonline.com/{TENANT}/v2.0"
    metadata = f"https://login.microsoftonline.com/{TENANT}{'' if v1 else '/v2.0'}/.well-known/openid-configuration"
    assert jwt.find("openid-config").attrib == {"url": metadata, "validate-connectivity": "false"}
    assert [n.text for n in jwt.findall("issuers/issuer")] == [issuer]
    assert [n.text for n in jwt.findall("audiences/audience")] == ["https://ai.azure.com"]
    client_claim = "appid" if v1 else "azp"
    rules = {n.attrib["name"]: n for n in jwt.findall("required-claims/claim")}
    assert set(rules) == {"ver", "tid", client_claim, "scp"}
    for name, values in {"ver": [version], "tid": [TENANT], client_claim: [CLIENT], "scp": sorted(scopes)}.items():
        expected = {"name": name, "match": "any" if name == client_claim else "all"}
        if name == "scp":
            expected["separator"] = " "
        assert rules[name].attrib == expected
        assert [n.text for n in rules[name]] == values
    assert inbound[1].attrib == {"name": "api-version", "exists-action": "override"}
    assert len(inbound[1]) == 1 and inbound[1][0].tag == "value" and inbound[1][0].text == "v1"
    assert inbound[2].attrib == {"name": "Origin", "exists-action": "override"}
    assert inbound[2].findtext("value") == "https://agent.example.com"
    backend = root.find("backend")
    assert len(backend) == 1 and backend[0].tag == "forward-request"
    assert backend[0].attrib == {"buffer-request-body": "false", "buffer-response": "false", "follow-redirects": "false"}
    for section in ["outbound", "on-error"]:
        nodes = root.find(section)
        assert len(nodes) == 3
        assert {n.attrib["name"] for n in nodes} == {"Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key"}
        assert all(n.tag == "set-header" and n.attrib["exists-action"] == "delete" and not list(n) for n in nodes)

    valid = {"exp": 2000, "iss": issuer, "aud": "https://ai.azure.com", "ver": version,
             "tid": TENANT, client_claim: CLIENT, "scp": " ".join(scopes)}
    assert accepts_claims(jwt, valid)
    assert accepts_claims(jwt, dict(valid, scp="extra " + valid["scp"] + " another"))
    invalid = {
        "absent_scope": {"scp": None}, "empty_scope": {"scp": ""},
        "partial_scope_prefix": {"scp": " ".join("prefix_" + s for s in scopes)},
        "partial_scope_suffix": {"scp": " ".join(s + "_extra" for s in scopes)},
        "comma_not_space": {"scp": ",".join(scopes) + ",other"},
        "tab_not_space": {"scp": "\t".join(scopes) + "\textra"},
        "app_only_roles": {"scp": None, "roles": ["FinOps.Read"]},
        "wrong_client": {client_claim: "00000000-0000-0000-0000-000000000099"},
        "principal_not_client": {client_claim: None, "oid": CLIENT},
        "wrong_client_claim": {client_claim: None, "azp" if v1 else "appid": CLIENT},
        "wrong_audience": {"aud": "https://wrong.example.com"},
        "wrong_tenant": {"tid": "00000000-0000-0000-0000-000000000099"},
        "wrong_issuer": {"iss": "https://wrong.example.com/"},
        "wrong_version": {"ver": "2.0" if v1 else "1.0"},
        "expired": {"exp": 999}, "missing_expiry": {"exp": 0},
    }
    if len(scopes) > 1:
        invalid["one_required_scope_missing"] = {"scp": scopes[0]}
    for name, changes in invalid.items():
        candidate = copy.deepcopy(valid)
        candidate.update(changes)
        assert not accepts_claims(jwt, candidate), (version, name)
    print(f"Delegated {version}: 2 accepted and {len(invalid)} rejected synthetic claim sets")

    # Documented override semantics, using the actual policy name/value. This
    # verifies the configuration, not native MCP's runtime query propagation.
    query_policy = inbound[1]
    for query in ["", "api-version=wrong", "api-version=wrong&api-version=other",
                  "api-version=v1&api-version=v1&keep=yes"]:
        pairs = [(k, v) for k, v in parse_qsl(query) if k != query_policy.attrib["name"]]
        pairs.extend((query_policy.attrib["name"], n.text) for n in query_policy)
        url = "https://foundry.example.com" + MCP_PATH + "?" + urlencode(pairs)
        parsed = urlsplit(url)
        assert parsed.path == MCP_PATH and "/mcp/mcp" not in parsed.path
        assert [v for k, v in parse_qsl(parsed.query) if k == "api-version"] == ["v1"]


def main():
    found = set()
    summary = None
    for line in Path(sys.argv[1]).read_text(encoding="utf-8-sig").splitlines():
        event = json.loads(line)
        name = event.get("@testrun")
        if event.get("type") == "test_summary":
            summary = event["test_summary"]
        if name == "toolbox_v1_create" and event.get("type") == "test_state":
            resources = {r["address"]: r["values"] for r in event["test_state"]["root_module"]["resources"]}
            check_delegated(resources["azapi_resource.policy"]["body"]["properties"]["value"], "1.0", ["user_impersonation"])
            api = resources["azapi_resource.this"]["body"]["properties"]
            assert api["mcpProperties"] == {"transportType": "streamable", "endpoints": {"message": {"uriTemplate": MCP_PATH}}}
            assert api["backendId"] == "toolbox" and api["path"] == "toolbox"
            backend = resources["azapi_resource.backend"]["body"]["properties"]
            assert backend == {"type": "Single", "protocol": "http", "url": "https://foundry.example.com",
                               "tls": {"validateCertificateChain": True, "validateCertificateName": True}}
            check_diagnostics(resources["azapi_resource.diagnostics"]["body"])
            assert resources["azapi_resource_action.subscription_free"]["body"] == {"properties": {"subscriptionRequired": False}}
            found.add(name)
        if name == "toolbox_v2_multiple_scopes" and event.get("type") == "test_plan":
            policy = next(r for r in event["test_plan"]["resource_changes"] if r["address"] == "azapi_resource.policy")
            check_delegated(policy["change"]["after"]["body"]["properties"]["value"], "2.0", ["user_impersonation", "read_catalog"])
            found.add(name)
    assert found == {"toolbox_v1_create", "toolbox_v2_multiple_scopes"}, found
    assert summary and summary["status"] == "pass", summary
    print("Rendered policies, fixed query contract, exact backend path and token-safe diagnostics passed offline.")
    print("Cryptographic JWT validation and native MCP forwarding were NOT executed; run the private pilot acceptance.")


if __name__ == "__main__":
    main()
