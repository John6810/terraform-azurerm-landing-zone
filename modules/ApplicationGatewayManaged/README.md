# ApplicationGatewayManaged

Fully Terraform-managed Application Gateway **WAF_v2**, global WAF policy and
Standard static public IP, or a caller-owned public IP reference. This is separate from the existing AGIC/manual
[ApplicationGateway](../ApplicationGateway/README.md) module. It does not change
that module, its state addresses or its defaults.

The leaf creates no resource group, subnet, private endpoint, vault, identity,
certificate, secret, NSG, route, DNS link, feature registration or backend
application. Existing infrastructure and one UAMI are supplied by the caller.
Use [WafStack](../WafStack/README.md) for the private certificate foundation and
progressive single-state composition.

## Inputs and outputs

| Input | Type | Default / requirement |
| --- | --- | --- |
| location | string | Required |
| resource_group_name | string | Required existing RG |
| subscription_acronym, environment, region_code, workload | string | Null; all four required when configuration.name is null |
| tags | map(string) | {} |
| identity_id | string | Required ARM ID of exactly one existing UAMI |
| diagnostics | object | Null, or { log_analytics_workspace_id = string, name = optional(string, "gateway-diagnostics") } |
| existing_public_ip | object | Null, or `{ id = string, sku_tier = string }`; never owned by this module |
| configuration | object | Required normal HTTPS or explicit closed bootstrap configuration; [full typed contract](CONTRACT.md) |

Outputs are nonsensitive scalars: **id**, **name**, **waf_policy_id**,
**public_ip_id**, **public_ip_address**, **private_ip_address**. The private IP
output is null when that frontend is omitted. No whole resource, PFX, password or
private key is exported.

The [fictional gateway inputs](examples/gateway.tfvars.json) demonstrate the
complete contract. These values identify no deployed subscription or application;
replace every environment-specific value in the consumer before planning.

## Public IP ownership and compatibility

Without `existing_public_ip`, the original IP configuration/name/zones/tags are
preserved. The resource now uses count, with a permanent compatible move:

```hcl
moved {
  from = azurerm_public_ip.this
  to   = azurerm_public_ip.this[0]
}
```

This applies inside `module.gateway[0]` too. No import or manual state operation
is required for existing callers. Native tests start from the published WAF
revision and verify a no-op move, with identical PIP attributes and no recreation.
Do not remove the move while older consumers may still upgrade.

For a separately owned IP, supply:

```hcl
existing_public_ip = {
  id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf"
  sku_tier = "Regional"
}
```

Object presence selects the mode even if its ID is unknown on the first plan.
No internal PIP instance then exists. The frontend and `public_ip_id` use the
exact supplied ID; `public_ip_address` comes from its read-only ARM lookup.
The leaf never creates, imports, deletes or retags an external IP. WafStack
passes its own reservation automatically. An explicit `configuration.public_ip_name`
must match the ID's name, rather than being ignored.

| Check | Evidence / timing |
| --- | --- |
| ARM ID syntax, same subscription as gateway subnet, explicit name consistency | Input validation when known; deferred if the ID is unknown |
| Returned ARM ID, Standard SKU, Static allocation, IPv4, region, zone coverage | `data.azurerm_public_ip.existing[0]` reads Azure and its postcondition must pass before the frontend is written |
| Regional tier | Required caller declaration. WafStack passes its resource attribute. Callers supplying an external IP verify its tier before use. |
| Available/unassociated IP for initial gateway creation, provider subscription, regional/zone support, final association compatibility | Verified/enforced by the consumer and Azure API; not inferred from ID syntax |

The PIP's explicit zones must include every configured gateway zone. The contract
conservatively rejects absent zone metadata for a zonal gateway; it does not
silently infer zones or rewrite an existing IP. Empty gateway zones remain
supported by the historical configuration. Azure has the final authority on
region/zone compatibility. Locations compare case-insensitively with spaces
removed. The reader needs `Microsoft.Network/publicIPAddresses/read` in the
same provider subscription. No permissions are granted by this module.
When the new IP or foundation dependencies are not yet created, the read is
safely deferred to apply; it does not control count/for_each.

Keep the selected owner/reference stable after deployment. Switching an existing
internally owned IP to a newly reserved IP is not a migration performed by this
input. Microsoft documents restrictions on changing an established gateway's
public IP; do not use destruction/recreation or ignore_changes to hide that change.
Changing an owned PIP's name/region/zones can also require replacement.

See [Microsoft: existing public IP](https://learn.microsoft.com/en-us/azure/virtual-network/ip-services/configure-public-ip-application-gateway)
and [frontend zone compatibility](https://learn.microsoft.com/en-us/azure/application-gateway/configuration-frontend-ip).

## Configuration contract

The exact names, types and optional defaults are in [CONTRACT.md](CONTRACT.md);
CI verifies this type against the leaf and WafStack. The six application maps
backend_pools, backend_settings, certificates, listeners, probes and routing_rules
are optional with {} defaults (also for explicit null). Normal mode still requires
all six maps to be nonempty and satisfy the original HTTPS/reference validations.
The main groups are:

| Field | Meaning |
| --- | --- |
| name, public_ip_name, waf_policy_name | Optional explicit names; default gateway name uses Naming, with pip-/waf- prefixes for the other resources |
| subnet_id | Caller-owned dedicated Application Gateway subnet |
| availability_zones | Explicit set selected from 1/2/3; [] for a deliberately non-zonal deployment |
| autoscale | Required min_capacity (integer 0..100) and max_capacity (2..125), min <= max |
| private_frontend_ip | Null, or a caller-reserved static IPv4; the public frontend is always created |
| http2_enabled | true by default |
| tls_policy_name | AppGwSslPolicy20220101S by default; only this and AppGwSslPolicy20220101 are accepted, both TLS 1.2 minimum |
| bootstrap_mode | false; true explicitly selects the closed waiting configuration described below |
| backend_pools | Default {}; normal mode requires nonempty maps of real IPv4/FQDN destinations |
| backend_settings | HTTPS port/probe, Host/SNI behavior, trusted roots, timeout, affinity and optional path override |
| certificates | Map of certificate name to versionless Key Vault **secret** URI |
| trusted_root_certificates | Optional map of public CA name to base64 DER .cer data |
| listeners | HTTPS publications: certificate_key, host_names, frontend (public/private), port |
| probes | Custom HTTPS health probes with path and explicit host or pick-host mode |
| routing_rules | Basic routing: listener_key, backend_pool_key, backend_settings_key, unique priority |
| http_redirects | Optional HTTP listeners that only redirect permanently to a named HTTPS listener |
| waf | Enabled policy, Prevention by default, versioned DRS/Bot sets and targeted tuning |
| lock | Optional resource-level lock on the gateway, default null; no RG lock |

Map keys are stable names of nested Azure objects. They must start with a letter,
contain only letters/digits/underscore/hyphen, be unique ignoring case within each
collection and be at most 70 characters. Explicit top-level resource names use
the same characters, maximum 76. Referenced map keys must exist; each HTTPS
listener must have exactly one route. All routing and redirect priorities are
unique integers 1..20000. HTTP and HTTPS cannot share a frontend port and duplicate
frontend/port/hostname listeners are rejected. The initial contract supports
Basic routes; it exposes no listener/path WAF overrides, path maps or rewrites.

## Explicit closed bootstrap before certificates

Set `configuration.bootstrap_mode = true` and omit all six application maps.
This is an explicit opt-in, never inferred from missing certificates or empty
maps. See [complete fictional inputs](examples/bootstrap.tfvars.json).

The **same** `azurerm_application_gateway.this` and
`azurerm_web_application_firewall_policy.this` create the definitive gateway and
policy, with the normal public IP ownership, zones, UAMI, WAF_v2, HTTP/2, modern
TLS policy, diagnostics and gateway `prevent_destroy` unchanged.

| Internal object | Fixed bootstrap configuration |
| --- | --- |
| Frontend port | port-80, HTTP port 80 on the public frontend |
| Listener | bootstrap-http, Http, no host, SNI, certificate or Key Vault reference |
| Pool | bootstrap-empty, no IP addresses or FQDNs |
| Backend settings | bootstrap-http, Http/80, affinity Disabled, 30-second timeout, no custom probe, host, TLS/SNI/root certificate configuration |
| Route | bootstrap-only, Basic, priority 20000, connects the listener to the empty pool and HTTP settings, no redirect |
| Custom WAF rule | BootstrapBlockAll, enabled MatchRule, priority 1, Block; one RequestUri / Regex / [".*"] condition, no selector, negation or transformation |

WAF must be enabled in **Prevention**; Detection is rejected because it only
logs a Block match. DRS 2.2 and Bot Manager 1.1 remain the defaults. Bootstrap
rejects **any** nonempty application map, HTTP redirects, trusted root
certificates, WAF exclusions and rule overrides. No option disables the internal
blocking rule or fills its pool. There is no application, certificate material,
secret lookup, fictitious host or test backend in this waiting configuration.

AzureRM 4.81.0 defaults `certificate_chain_validation_enabled` and
`sni_validation_enabled` to true even for an HTTP backend and includes them in
its expanded ARM settings. The module omits those arguments in the bootstrap
block; no TLS connection or SNI name is configured. It does not set these
booleans false or weaken the normal HTTPS validation to hide provider defaults.

This is not an HTTP application hosting mode. Keep client port 80 blocked in the
caller-owned NSG; no opening is required by this module. The WAF rule acts only
if a request reaches the gateway: a client stopped at the NSG cannot be promised
an HTTP 403 response. Redirects are prohibited because Application Gateway
redirect rules bypass custom WAF rules. Subscription feature registration,
subnet delegation, Azure management/health traffic and other network prerequisites
remain the caller's responsibility before first gateway creation.

Capacity remains explicit and configurable. A waiting example uses
`autoscale = { min_capacity = 0, max_capacity = 2 }`; minimum zero means no
reserved instance capacity, **not zero fixed gateway cost**. Review sizing before
application publication.

To publish HTTPS, set `bootstrap_mode = false` and supply the complete validated
application maps and versionless Key Vault secret URIs. This removes only the
bootstrap nested blocks and BootstrapBlockAll, and adds the HTTPS application
blocks on the same gateway/policy. No bootstrap-dependent resource count,
additional resource block, ignore_changes, moved/import or state migration is
introduced. Preserve names, subnet, zones, IP ownership and foundation inputs.
Native synthetic-state tests verify in-place updates and unchanged IDs, outputs
and diagnostics; the consumer must still review its real plan before applying.

Reverting HTTPS to bootstrap is an explicit **publication outage**, visible as
nested configuration and WAF rule updates in the plan. `gateway = null` in
WafStack requests removal of the gateway; it is not a stop/wait operation.

## Certificate ownership and TLS

Server certificates are referenced only as
**https://example-vault.vault.azure.net/secrets/example-name**, optionally ending
with a slash. Versioned references, /certificates/, PFX payloads and passwords are
rejected. This URI contract targets Azure public cloud.

Venafi or another separately authorized publisher imports and renews the
certificate outside Terraform. Application Gateway requires an enabled,
software-backed PFX certificate with an exportable private key in Key Vault.
The runtime UAMI needs **Key Vault Secrets User**, scoped to that dedicated
certificate vault. This module creates no grant; WafStack supplies that exact
grant. The Terraform deployer does not need to retrieve the PFX or discover the
secret URI through a data-plane lookup when the URI is already supplied.

Application Gateway polls for renewed certificates approximately every four
hours; gateway configuration changes also trigger a check. A versionless URI
lets it follow new versions. Terraform manages the reference and publication
configuration, not certificate material or renewal. Static validation cannot
prove that a secret exists, is enabled, has the right SANs, or contains a usable
certificate: the consumer verifies those conditions before enabling HTTPS publication.

In normal application mode, backend protocol is HTTPS. Both native
certificate_chain_validation_enabled and sni_validation_enabled stay true;
attempts to set them false or to select Http are rejected. With host_name null
and pick_host_name_from_backend_address false, the incoming Host header is
preserved. Set sni_name explicitly when the backend needs a specific TLS server
name. Otherwise Azure uses its normal SNI selection behavior. A host override
and pick-host-from-backend cannot be enabled together.

For an internal PKI, supply the **public** root certificate:

~~~hcl
trusted_root_certificates = {
  corporate = filebase64("certificates/corporate-root.cer")
}
backend_settings = {
  web = {
    probe_key                     = "web"
    sni_name                      = "web.example.invalid"
    trusted_root_certificate_keys = ["corporate"]
  }
}
~~~

The .cer input is public CA material, not a server PFX or private key. It is
deliberately separate from listener secret references. AzureRM marks this field
sensitive even for public CA data; it is never returned in module outputs.
Trust-chain verification is not disabled for a private PKI.

A probe must either specify host, or enable
pick_host_name_from_backend_http_settings. Pick-host probes require an explicit
backend host_name or pick_host_name_from_backend_address; otherwise set a probe
host separately while preserving the incoming Host header for requests.
Timeouts are configurable; Azure permits up to 86400 seconds for private backends
but external backends have a lower service limit (240 seconds).

## WAF and HTTP redirection

The global policy is always enabled. Defaults are **Prevention**,
**Microsoft_DefaultRuleSet 2.2** and **Microsoft_BotManagerRuleSet 1.1**.
Detection is an explicit caller choice in normal mode only. DRS 2.1 remains an explicit supported
version choice; no existing policy is upgraded by this module. Body inspection,
body enforcement and upload enforcement are enabled (128 KB inspection/body
limit, 100 MB upload limit).

Optional rule_overrides target a drs/bot ruleset, one named rule group and
explicit rule IDs. Omitted enabled defaults to true, avoiding AzureRM's
disabled-rule default when a rule override is supplied. Optional exclusions
require a selector and explicit rule IDs/group; global/EqualsAny exclusions and
empty whole-group overrides are rejected. Review tuning against the selected
ruleset version; the module does not maintain a separate catalogue of valid
rule/group combinations.

In normal mode, HTTP listeners can only be created through http_redirects. Each is connected to
a Permanent redirect with path/query preservation and no backend pool/settings.
The target is one of this gateway's HTTPS listeners. HTTPS is the only
application publication protocol to a populated backend.

force_firewall_policy_association allows policy association even when the policy
differs from legacy inline WAF Config. **It does not supersede policies attached
to listeners or paths.** This module exposes no such override and defines no
inline waf_configuration.

There is no ignore_changes on publication or policy configuration. Changes to
certificates, listeners, pools, HTTPS settings, probes, routes and WAF remain
planned updates. The gateway retains prevent_destroy: removal, name changes or
zone changes that require replacement must be handled as a separately reviewed
lifecycle operation.

## Network isolation and private Key Vault

The public frontend is a supported production interface, including with
Application Gateway network isolation. Platform owns registration of
Microsoft.Network/EnableApplicationGatewayNetworkIsolation, the dedicated
subnet's delegation to Microsoft.Network/applicationGateways, NSGs, routes,
DNS links/forwarding and egress. This module registers or configures none of them.
Capabilities are determined when the gateway is provisioned; plan the subnet
and subscription prerequisites before first creation.

With isolation, a public inbound frontend can coexist with restricted outbound
access. Keep required AzureLoadBalancer health probes and explicitly allow
application traffic, private vault access and any required backend/certificate
validation egress. Do not copy unrestricted internet rules as a workaround.
The supported egress/route behavior differs from a traditional non-isolated
gateway; follow the official deployment guidance.

For a private vault, link its privatelink.vaultcore.azure.net zone to the
Application Gateway VNet, **also when custom DNS is used**, and provide routing
to the PE. A PE in a different VNet does not create this link or reachability.
No public vault access, service endpoint or AzureServices bypass is needed for
the private-endpoint route.

## Diagnostics

The optional setting uses the existing DiagnosticSettings module exactly once:
ApplicationGatewayAccessLog, ApplicationGatewayFirewallLog and AllMetrics, with
Dedicated Log Analytics tables (AGWAccessLogs/AGWFirewallLogs). Performance logs
are v1-only and are not configured. AllMetrics exports only metrics that support
diagnostic export; it is not a promise that every Azure Monitor metric appears
in AzureMetrics. No second stack-owned gateway setting is created.

## Verification and release notes

This revision requires AzureRM 5.x. CI compares the published and current
gateway implementations with the same selected provider and exercises the
native backend TLS controls, DRS 2.2 and gateway lifecycle on synthetic state.
When adopting 5.x in a workspace using 4.x, review a refreshed plan against
that workspace's state. Confirm the gateway, WAF policy and public IP retain
their IDs and the gateway frontend still references the intended IP.

From this module directory:

~~~text
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
python ../../scripts/test-waf-modules.py --module ApplicationGatewayManaged
~~~

The CI gate runs 68 mock scenarios without Azure authentication, verifies the
typed contract and evaluated plans, and runs nine native offline transitions against
new synthetic state: compatible legacy PIP move, publication update, policy update,
external-IP no-op and external-IP policy update, bootstrap no-op, bootstrap to
HTTPS, HTTPS no-op after transition and explicit return to bootstrap. The external ARM read is stubbed
only in temporary native fixtures; mock tests exercise its postconditions.
Native plans use a rejecting proxy, fake CLI responses, disabled update checks
and -refresh=false. They never read a consumer state, refresh Azure or apply.
The committed public-root.cer is a fictitious public test CA; its private key
was not retained.

### Security scan coverage

CKV_AZURE_217 flags the bootstrap HTTP listener without considering the explicit
mode, targetless pool or effective WAF block. Its exception is restricted to
this resource and this check; no global skip or baseline change is added.
The CI contract gate inspects every successful normal-mode publication and
requires HTTPS with a certificate, or an HTTP redirect with no backend target.
Bootstrap is independently checked for exactly one empty pool/HTTP route and
the complete enabled Prevention/RequestUri/Regex/Block condition. Negative tests
reject every application map, redirect, WAF bypass and Detection in bootstrap.
Native plans verify that the block disappears only with the HTTPS transition.
The source scanner exception is not a claim that bootstrap serves HTTPS.

CKV_AZURE_218 cannot resolve the nested TLS default of a required configuration
object. Its resource-local exception is covered by the strict TLS-policy
validation, negative legacy-policy test and evaluated-plan check.
CKV_AZURE_135 recognizes legacy OWASP versions rather than Microsoft DRS; the
requested DRS/Bot versions are independently asserted. The repository baseline
also records two exact new Naming call paths using the same already-accepted
dependency. No global security check is disabled for this addition.

### Changelog — next global release

- Add explicit closed bootstrap with a targetless HTTP listener and an enforced
  Prevention BlockAll rule; transition to complete HTTPS on the same resources.
  Normal-mode validation and existing default behavior remain unchanged.

- Accept an explicit external public IP, validate its supported ARM properties
  and declared Regional tier, and preserve internal IPs with a permanent moved
  block. Provider constraints and all other resource addresses/defaults stay unchanged.
- Add a separate declarative WAF_v2 module with URI-only Key Vault certificates,
  enforced backend TLS/SNI checks, targeted WAF tuning, optional private frontend
  and redirect-only HTTP. Keep ApplicationGateway/AGIC unchanged.

## References

- [Key Vault certificates and permissions](https://learn.microsoft.com/azure/application-gateway/key-vault-certs)
- [Backend HTTPS/Host/SNI settings](https://learn.microsoft.com/azure/application-gateway/configuration-http-settings)
- [Ruleset support policy](https://learn.microsoft.com/azure/web-application-firewall/ruleset-support-policy?pivots=application-gateway)
- [Private deployment and network isolation](https://learn.microsoft.com/azure/application-gateway/application-gateway-private-deployment)
- [forceFirewallPolicyAssociation API meaning](https://learn.microsoft.com/dotnet/api/microsoft.azure.management.network.models.applicationgateway.forcefirewallpolicyassociation)
- [Diagnostic categories](https://learn.microsoft.com/azure/azure-monitor/reference/supported-logs/microsoft-network-applicationgateways-logs)

- [Create a gateway with an empty backend pool](https://learn.microsoft.com/azure/application-gateway/quick-create-portal#backends-tab)
- [Custom WAF rules, Regex, Prevention and redirect limitations](https://learn.microsoft.com/azure/web-application-firewall/ag/custom-waf-rules-overview)
- [Autoscaling and fixed costs at minimum zero](https://learn.microsoft.com/azure/application-gateway/application-gateway-autoscaling-zone-redundant)
