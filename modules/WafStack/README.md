# WafStack

One Terraform composition for one Terragrunt WAF directory/state. Start with a
private certificate vault and its reader identity; add the declarative
Application Gateway either in explicit closed bootstrap before certificates, or
in normal HTTPS mode when applications and certificates are ready.
No provisional assembly or later state migration is required between phases.

| Stable address | Owner |
| --- | --- |
| module.vault | Existing KeyVaultStack: vault + PE + DNS zone group |
| module.identity | Existing ManagedIdentity: UAMI + role_assignments["certificates"] |
| module.vault_diagnostics | Existing DiagnosticSettings, optional "vault" entry |
| azurerm_public_ip.this[0] | Optional independently owned public IP; present when public_ip != null |
| module.gateway[0] | New ApplicationGatewayManaged, present only when gateway != null |

The RG and its existing lock remain caller-owned. The stack adds no CMK/DES,
certificate, secret, password, Entra application, federation, network link,
route, NSG or implicit global permission.

## Input contract

| Input | Type | Default / requirement |
| --- | --- | --- |
| subscription_acronym | string | Required |
| environment | string | Required |
| region_code | string | Required |
| workload | string | "waf" |
| location | string | Required |
| resource_group_name | string | Required, existing RG |
| tenant_id | string | null: child provider-based detection |
| tags | map(string) | {} |
| vault | object | Required; fields below |
| identity | object | Required; fields below |
| diagnostics | object | null; fields below |
| public_ip | object | **null**, or explicit name/zones and optional tags; see below |
| gateway | object | **null**, or the [complete typed gateway contract](../ApplicationGatewayManaged/CONTRACT.md) |

vault fields:

| Field | Type | Default / requirement |
| --- | --- | --- |
| name | string | Required dedicated vault name |
| subnet_id | string | Required existing PE subnet ID |
| private_dns_zone_ids | list(string) | Required nonempty existing privatelink.vaultcore.azure.net IDs |
| pe_private_ip_address | string | null (dynamic), or caller-reserved static IPv4 |
| pe_custom_network_interface_name | string | null |
| kv_suffix | string | null: derive PE name with workload |
| soft_delete_retention_days | number | 90 |
| purge_protection_enabled | bool | true |
| tags | map(string) | {}, overrides common tags |

The vault is Standard, uses RBAC and has public access disabled. Its firewall is
Deny/None with empty IP and service-endpoint lists. VM deployment, template
deployment and legacy disk-encryption access are false. Current-user data-plane
access and an administrative group grant are disabled. No AzureServices
exception is introduced for this private certificate vault.
The existing children's DNS-group lifecycle is retained unchanged; supply the
correct zone IDs at creation and review later DNS ownership changes separately.

identity is { name = string, tags = optional(map(string), {}) }. The only grant
created by this stack is **Key Vault Secrets User** at this vault's scope:

~~~text
module.identity.module.role_assignments["certificates"].azurerm_role_assignment.this
~~~

The existing child sets principal_type to ServicePrincipal and skips the Entra
service-principal propagation check for the new UAMI. The role key is a literal;
both scope and principal can remain unknown in the first plan. No conditional
resource count or key is derived from either ID.

diagnostics is an optional object:

~~~hcl
diagnostics = {
  log_analytics_workspace_id = "<existing workspace ARM ID>"
  vault                      = true # default
  gateway                    = true # default; effective only when gateway is configured
  vault_name                 = "vault-diagnostics"   # default
  gateway_name               = "gateway-diagnostics" # default
  vault_log_category_group   = null # default; or "audit" / "allLogs"
}
~~~

By default, vault diagnostics explicitly enable **AuditEvent** and **AllMetrics**,
with destination type left null (AzureDiagnostics). Optional
`vault_log_category_group` accepts exactly `null`, `"audit"` or `"allLogs"`.
A group replaces the explicit AuditEvent category with one category-group block;
no duplicate category or second diagnostic is created. `diagnostics = null`
disables both diagnostics; `vault = false` disables only the vault setting,
including when a valid group is selected.

The `audit` group currently includes **AuditEvent and AzurePolicyEvaluationDetails**
(category membership verified by the consumer on 2026-11-05). It therefore
preserves existing audit collection **and adds another category**. It follows
future Microsoft additions to the audit group. `allLogs` selects all supported
log categories and follows their evolution. Review ingestion volume, cost and
retention; neither group is a content-neutral alias for AuditEvent.

For adoption, preserve the supplied diagnostic name, target and workspace, and
add `vault_log_category_group = "audit"` to the existing diagnostics object.
The resource address stays
`module.vault_diagnostics.azurerm_monitor_diagnostic_setting.this["vault"]`.
AllMetrics and the null destination type stay unchanged. No import, state move,
second setting or destruction is needed. The consumer must review a complete
WAF-unit plan showing only an in-place vault diagnostic update, then apply that
reviewed plan and confirm one diagnostic, the selected group and a clean plan.
This module's offline tests do not prove Azure's current category membership or
the live consumer plan.

See [Azure Monitor category groups](https://learn.microsoft.com/azure/azure-monitor/platform/diagnostic-settings#category-groups)
and [Key Vault log categories](https://learn.microsoft.com/azure/azure-monitor/reference/supported-logs/microsoft-keyvault-vaults-logs).
Gateway diagnostics are forwarded to the gateway child,
which alone creates its access/firewall/metrics setting. There is no duplicate
gateway diagnostic owner and no v1 Performance log category.

gateway has exactly the leaf's configuration type. It contains naming overrides,
subnet, zones, explicit autoscale, pools, HTTPS settings, versionless secret
URIs, HTTPS listeners, probes, routing rules and optional HTTP redirects,
private frontend, public CA roots and targeted WAF tuning. Its server
certificate URIs must reference **this stack's vault**; another vault is rejected.
WafStack supplies the UAMI and does not accept a second identity or policy owner.

## Optional public IP reservation

```hcl
public_ip = {
  name               = "pip-example-waf"
  availability_zones = ["1", "2", "3"]
  tags               = { Component = "frontend" } # optional; overrides common tags
}
gateway = null
```

This adds exactly one **IPv4 / Standard / Regional / Static** public IP in the
stack's existing resource group and region. It creates no gateway, WAF policy,
listener, backend or certificate, and requires no application/TLS placeholders.
The resource address is `azurerm_public_ip.this[0]`, independent of `gateway`.
There is no additional time anchor; tags are precisely `merge(tags, public_ip.tags)`.
No DNS label, prefix, edge zone, routing/acceleration IP tag, DDoS IP Protection
plan or other resource is enabled. Azure's existing inherited DDoS default remains.
A reserved Standard IP is billed while reserved, even before gateway activation;
check the current [public IP pricing](https://azure.microsoft.com/pricing/details/ip-addresses/).

`name` is explicit, 1..76 characters, starts with a letter and uses letters,
digits, underscores or hyphens. `availability_zones` is a required non-null set
selected from 1/2/3; an explicit empty set is accepted for a non-zonal region.
Azure validates availability in the selected region. When the gateway is enabled,
its zones must be a subset of the reservation's zones; an explicit
`gateway.public_ip_name` must match the reservation's name (case-insensitive).
The leaf additionally reads the actual PIP properties before writing its frontend.

The stack supplies `existing_public_ip = { id, sku_tier }` to its leaf from the
owned resource. Selection uses object presence, not a computed ID. The PIP's
ID, address, name, zones, tags and state address remain unchanged when a complete
gateway is supplied. `public_ip_id` and `public_ip_address` are available as soon
as the reservation is created; gateway and policy outputs remain null meanwhile.

Leaving `public_ip = null` preserves historical behavior: a configured gateway
owns its own PIP inside `module.gateway[0]`. This option does **not** transfer an
existing gateway's PIP to the stack. Do not turn it on to rehome a live internal
PIP: that is a different ownership change requiring a separately reviewed migration.
The leaf's permanent `moved` block only changes its historical PIP address from
`azurerm_public_ip.this` to `azurerm_public_ip.this[0]`, with no attribute change.

Setting a previously configured `public_ip` to null is an explicit destruction
request for the reservation, including while the gateway is null. Renaming it
or changing its zones/region can force replacement and lose the reserved address.
Never use removal/recreation to switch an established gateway's frontend: Azure
restricts changing that public IP after creation. Keeping `public_ip` configured
retains stack ownership independently of the optional gateway's lifecycle.

## Progressive phases

1. **Foundation:** leave gateway null. Supply the existing RG, private DNS zone
   IDs and PE subnet/address, tenant, names and tags. The plan contains the
   vault/PE, UAMI and one vault-scoped reader grant, plus optional vault diagnostics.
   With public_ip null, there is no gateway, PIP, WAF policy, listener or certificate placeholder.
2. **Optional reservation:** set public_ip while gateway remains null. Only the
   independent PIP is added; all existing foundation resources remain unchanged.
3. **Optional closed gateway bootstrap:** prepare network prerequisites, then
   supply gateway with bootstrap_mode = true and all application maps omitted.
   The definitive module.gateway[0] and its diagnostics are added. A reservation
   is reused, otherwise the leaf creates the historical internal PIP. No
   certificate or application must be provisioned just to create this gateway.
4. **HTTPS publication:** set bootstrap_mode = false and supply the complete
   real certificate/application maps. Only nested gateway configuration and the
   internal WAF block rule change; gateway, policy, IP and foundation IDs remain.
   Direct creation with complete HTTPS inputs remains supported as before.

The default fixture has eight foundation resources including child time anchors,
or nine with vault diagnostics. Enabling its gateway adds four child resources
(time, gateway, WAF policy, PIP), or five with gateway diagnostics. The committed
native fixtures prove no foundation update/replacement for these transitions.
A reservation adds exactly one resource. With it, enabling the gateway adds
three child resources (time, gateway, policy), or four with gateway diagnostics.
Real Platform plans remain the acceptance evidence for actual infrastructure.

[Foundation example](examples/foundation.tfvars.json) and
[gateway example](examples/gateway.tfvars.json), plus
[reservation example](examples/reservation.tfvars.json) and its
[activated gateway](examples/reserved-gateway.tfvars.json), are complete **fictional input
files**, not deployment recommendations. They use dummy subscription IDs,
example.invalid hostnames and a separate 10.20.x.x address space. Do not reserve
or reuse Platform IPs from these examples. Platform owns IP reservations,
including checking all occupied PE addresses.

Setting gateway back to null after creation is a destruction request, not a
migration. The child gateway's prevent_destroy remains active. Changing names
or availability zones can require replacement; inspect plans before modifying
an established deployment.

## Closed bootstrap contract

`gateway` and the leaf's `configuration` share the exact same schema:
`bootstrap_mode = optional(bool, false)`. The six application maps
`backend_pools`, `backend_settings`, `certificates`, `listeners`, `probes` and
`routing_rules` default to `{}`. In normal mode all remain required to be
nonempty and valid; omitting them never infers bootstrap.

```hcl
gateway = {
  name               = "agw-example-waf"
  waf_policy_name    = "waf-example"
  subnet_id          = "<existing AppGW subnet ARM ID>"
  availability_zones = ["1", "2", "3"]
  autoscale          = { min_capacity = 0, max_capacity = 2 }
  bootstrap_mode     = true
}
```

Keep an existing `public_ip` reservation configured with compatible zones. The
stack passes its exact ID even when unknown at the first plan; there is no
second IP. See [complete fictional bootstrap inputs](examples/bootstrap.tfvars.json)
and the leaf's [exact closed configuration](../ApplicationGatewayManaged/README.md#explicit-closed-bootstrap-before-certificates).

Bootstrap creates one public HTTP/80 listener `bootstrap-http`, a genuinely
empty pool `bootstrap-empty`, minimal HTTP settings and Basic route
`bootstrap-only` (priority 20000). The same WAF policy must be enabled in
Prevention with `BootstrapBlockAll` (priority 1, Block, RequestUri Regex `.*`).
All application/redirect/root-certificate maps and WAF exclusions/overrides must
be empty. Detection and disabling WAF are rejected. It is not HTTP application
hosting, and no certificate/secret material or data-plane lookup is introduced.

Keep client HTTP/80 blocked in the Platform NSG. Do not open it for bootstrap;
WAF only blocks requests that actually reach it, so no HTTP 403 response is
promised through an NSG deny. The example capacity 0..2 remains configurable;
minimum zero does not remove the fixed gateway charge. Review capacity before
publishing applications.

The transition keeps these exact addresses, IDs and diagnostics sources:
`module.gateway[0].azurerm_application_gateway.this` and
`module.gateway[0].azurerm_web_application_firewall_policy.this`, the IP owner,
vault/PE and UAMI including its `certificates` grant. No bootstrap-driven count,
second gateway, import or state migration is needed. Preserve infrastructure
inputs while changing only bootstrap_mode and application maps. Certificates
remain versionless Key Vault secret URIs. Going back to bootstrap interrupts
HTTPS publication; `gateway = null` requests destruction, not a waiting mode.

## Ordering, permissions and readiness

The dependency graph includes complete child modules:

~~~mermaid
flowchart LR
  V[Private vault + PE + DNS group] --> I[UAMI + vault-scoped Secrets User grant]
  I --> G[Application Gateway + WAF + public frontend]
  V --> G
~~~

A successful ARM write does not prove immediate RBAC/DNS propagation. No arbitrary
sleep, provisioner, CLI mutation, public-vault workaround or disabled TLS check
is used. Wait for propagation operationally and retry a fresh reviewed plan if
needed. The Terraform deployer needs the relevant ARM create/update, UAMI
assignment and vault-scoped role-assignment permissions; these modules create no
Owner/Contributor/Key Vault Administrator grant. They do not require inherited
subscription/MG Key Vault data-plane administrator rights. Venafi's publishing
identity and rights are prepared separately.

Before creating either gateway mode, Platform verifies network/DNS, subnet and
subscription prerequisites below. Certificate and backend readiness apply
before **HTTPS publication**, not before closed bootstrap:

- Venafi has imported an enabled, software-backed PFX certificate with an
  exportable private key and correct hostnames. Only its versionless secret URI
  is passed to Terraform; no PFX data source or secret lookup is used.
- Application Gateway's VNet is linked to the private vault DNS zone even with
  custom DNS, and resolves/reaches the PE. Creating a PE/group in the Shared VNet
  does not establish the NVA VNet's DNS link, routes or NSG permissions.
- The dedicated AppGW subnet and subscription are prepared for the chosen
  network-isolation mode, including feature registration and delegation when
  required. The public frontend remains supported with network isolation.
- Backend TLS/SNI, trust chains and health probes match the applications behind
  the supplied backend addresses. Platform configures any Palo DNAT/SNAT and
  routing separately.

See the leaf's [network and certificate guidance](../ApplicationGatewayManaged/README.md)
for service constraints, renewal behavior and exact force-policy semantics.

## Outputs

All outputs are scalar IDs/names/IPs and nonsensitive:

| Output | Meaning |
| --- | --- |
| key_vault_id | Dedicated vault ARM ID |
| key_vault_name | Vault name |
| key_vault_uri | Vault URI |
| private_endpoint_id | Vault PE ARM ID |
| private_endpoint_ip | Vault PE private IP |
| identity_id | UAMI ARM ID |
| identity_principal_id | UAMI service principal object ID |
| identity_client_id | UAMI client ID |
| certificate_reader_role_assignment_id | The "certificates" grant ID |
| application_gateway_id | Gateway ARM ID, null until gateway is configured |
| waf_policy_id | Global policy ARM ID, null until gateway is configured |
| public_ip_id | Reserved IP ARM ID, otherwise gateway-owned IP ID; null if neither is configured |
| public_ip_address | Reserved IP address, otherwise gateway-owned address; null if neither is configured |

## Verification and changelog

This revision requires AzureRM 5.x. CI uses Terraform 1.12.2 and the same
selected provider for the published and current WAF implementations to verify
the native backend TLS controls, DRS 2.2 and resource lifecycles.
When adopting 5.x in a workspace using 4.x, review a refreshed plan against
that workspace's state. Verify the vault, private endpoint, identity and
existing gateway resources retain their IDs and diagnostic targets.

From this module directory:

~~~text
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
python ../../scripts/test-waf-modules.py --module WafStack
~~~

CI runs both new contract gates and the unchanged ApplicationGateway and
KeyVaultStack tests. Changes to the Python gates also trigger this matrix.
The WafStack gate includes 29 mock cases, exact address/value comparisons,
unknown network-input/PIP-ID assertions, output checks and complete dependency-graph checks.
Twelve native AzureRM transitions use newly generated synthetic state to prove
foundation compatibility, single-PIP reservation, unchanged reservation, gateway
activation with that exact IP, explicit reservation removal, and the legacy
gateway/PIP upgrade, reservation to bootstrap, bootstrap/HTTPS no-op plans and
both explicit transitions. The leaf has 68 mock and nine native transitions. Both gates
compare default creation against the bundled `tests/fixtures/native-baseline` sources
from WAF revision `ba864abaca05cc773c909907c57b778c6d5125e9` and verify the explicit `moved` addresses.

Native tests use fake CLI responses, a rejecting network proxy, disabled update
checks and -refresh=false. Init may download providers/Naming. No Azure request,
real state, cross-state merge, refresh, apply or deployment occurs in the tests.
They verify provider planning, not Azure certificate validity, propagation or
network reachability.

Changelog — next global release: add WafStack and ApplicationGatewayManaged with
a private, least-privilege foundation and a complete optional declarative WAF_v2
gateway. Existing AGIC and KeyVaultStack resource implementations stay unchanged.

References: [Key Vault certificates](https://learn.microsoft.com/azure/application-gateway/key-vault-certs),
[network isolation](https://learn.microsoft.com/azure/application-gateway/application-gateway-private-deployment),
[WAF rulesets](https://learn.microsoft.com/azure/web-application-firewall/ruleset-support-policy?pivots=application-gateway),
[vault logs](https://learn.microsoft.com/azure/azure-monitor/reference/supported-logs/microsoft-keyvault-vaults-logs).

Closed-bootstrap addition: permit creation before certificates with an explicit
Prevention BlockAll policy and empty backend, while preserving all foundation
and gateway resource addresses. Normal HTTPS defaults/validation stay unchanged.

Vault diagnostic category-group addition: optional `vault_log_category_group`
selects audit/allLogs without changing existing default collection or diagnostic
ownership. Eight mock scenarios cover legacy/null, both groups, invalid values
and disabled diagnostics, including exact rendered target/name/destination/metrics.
