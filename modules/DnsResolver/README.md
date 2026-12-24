# DnsResolver

Deploys an Azure DNS Private Resolver with an inbound endpoint (receives DNS queries from VNets/Palo), an optional outbound endpoint, and optional DNS forwarding rules with VNet links.

Optional `query_logging` composes a separate DNS Resolver Policy, one link to
the Resolver's existing VNet, and a diagnostic setting to an existing Log
Analytics workspace. It defaults to null and does not change Resolver,
endpoint, forwarding, lock or role-assignment configuration.

## BREAKING — v0.2.55

The module no longer creates its own `azurerm_resource_group`. Callers must supply a pre-existing resource group via the new **required** `var.resource_group_name`.

**New required inputs:**
- `resource_group_name` — ARM name of the pre-existing RG.
- `workload` — required when using convention naming (name=null).

**New optional inputs:**
- `lock` — optional CanNotDelete / ReadOnly management lock on the resolver.
- `role_assignments` — map of RBAC grants at the resolver scope.

### Migration recipe

1. Create the resource group outside this module (e.g. via the `ResourceGroup` module) before upgrading.

2. Move the existing state entries out of the module:

```bash
# Remove the inline RG from state (it stays in Azure — destroy=false tombstone handles it)
terraform state rm 'module.dns_resolver.azurerm_resource_group.this'

# Move the resolver + endpoints + ruleset + rules + links to the new addresses
terraform state mv \
  'module.dns_resolver.azurerm_private_dns_resolver.this' \
  'module.dns_resolver.azurerm_private_dns_resolver.this'

terraform state mv \
  'module.dns_resolver.azurerm_private_dns_resolver_inbound_endpoint.this' \
  'module.dns_resolver.azurerm_private_dns_resolver_inbound_endpoint.this'

# (Addresses are unchanged — the mv is a no-op for the resolver/endpoints.
#  Only the RG needs removing from state.)
```

3. Update your module call:

```hcl
# Before (v0.2.54 and earlier)
module "dns_resolver" {
  source = "..."

  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  location             = "germanywestcentral"
  # ...
}

# After (v0.2.55+)
module "dns_resolver" {
  source = "..."

  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "hub"            # NEW — required for convention naming
  location             = "germanywestcentral"
  resource_group_name  = "rg-net-prod-gwc-dns-resolver"  # NEW — caller-managed RG
  # ...
}
```

## Usage

### Standalone

```hcl
module "dns_resolver" {
  source = "../DnsResolver"

  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "hub"
  location             = "germanywestcentral"
  resource_group_name  = "rg-net-prod-gwc-dns-resolver"

  virtual_network_id  = "/subscriptions/.../virtualNetworks/vnet-net-prod-gwc-hub"
  inbound_subnet_id   = "/subscriptions/.../subnets/snet-net-prod-gwc-dns-in"
  inbound_private_ip  = null # Preserve dynamic allocation for an existing dynamic endpoint.
  outbound_subnet_id  = "/subscriptions/.../subnets/snet-net-prod-gwc-dns-out"

  forwarding_rules = {
    onprem = {
      domain_name = "corp.example.com."
      target_dns_servers = [
        { ip_address = "10.0.0.4" },
        { ip_address = "10.0.0.5" }
      ]
    }
  }

  ruleset_vnet_links = {
    hub   = "/subscriptions/.../virtualNetworks/vnet-net-prod-gwc-hub"
    spoke = "/subscriptions/.../virtualNetworks/vnet-api-prod-gwc-spoke"
  }

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/DnsResolver"
}

inputs = {
  subscription_acronym = include.sub.locals.subscription_acronym
  environment          = include.root.inputs.environment
  region_code          = include.root.inputs.region_code
  workload             = "hub"
  location             = include.root.inputs.location
  resource_group_name  = dependency.rg.outputs.name
  virtual_network_id   = dependency.hub_vnet.outputs.id
  inbound_subnet_id    = dependency.subnet.outputs.subnet_ids["snet-net-prod-gwc-dns-in"]
  inbound_private_ip   = null
  tags                 = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |
| azapi | ~> 2.13 |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| name | Optional. Explicit name. If null, computed from naming components. | `string` | `null` | No |
| subscription_acronym | Subscription acronym (e.g. net) | `string` | `null` | No |
| environment | Environment (e.g. prod, nprd) | `string` | `null` | No |
| region_code | Region code (e.g. gwc) | `string` | `null` | No |
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Pre-existing Resolver resource group | `string` | -- | Yes |
| workload | Naming component when name is null | `string` | `null` | Conditional |
| query_logging | Optional policy/link/diagnostic configuration (see below) | `object` | `null` | No |
| tags | Tags to apply | `map(string)` | `{}` | No |
| virtual_network_id | VNet ID in which to deploy the resolver | `string` | -- | Yes |
| inbound_subnet_id | Subnet ID for the inbound endpoint (Microsoft.Network/dnsResolvers delegation required) | `string` | -- | Yes |
| inbound_private_ip | Static private IP for the inbound endpoint. If null, dynamic allocation. | `string` | `null` | No |
| additional_inbound_endpoints | Extra static inbounds keyed by stable keys, each with name/subnet_id/private_ip_address | `map(object({...}))` | `{}` | No |
| outbound_subnet_id | Subnet ID for the outbound endpoint. If null, no outbound endpoint. | `string` | `null` | No |
| forwarding_rules | Map of DNS forwarding rules. Key = rule name. | `map(object({ domain_name = string, target_dns_servers = list(object({ ip_address = string, port = optional(number, 53) })), enabled = optional(bool, true) }))` | `{}` | No |
| ruleset_vnet_links | Map of name => VNet ID to link to the forwarding ruleset | `map(string)` | `{}` | No |

## Outputs

| Name | Description |
|------|-------------|
| id | The ID of the DNS Private Resolver |
| name | The name of the DNS Private Resolver |
| resource | Complete DNS Private Resolver resource object |
| inbound_endpoint_ip | The private IP address of the inbound endpoint (use as DNS forwarder) |
| inbound_endpoint_id | The ID of the inbound endpoint |
| additional_inbound_endpoint_ids | Map of additional inbound key to ID; excludes the primary |
| additional_inbound_endpoint_ips | Map of additional inbound key to static IPv4; excludes the primary |
| outbound_endpoint_id | The ID of the outbound endpoint (null if not created) |
| forwarding_ruleset_id | The ID of the DNS forwarding ruleset (null if not created) |
| lock_id | Resolver lock ID (null if not configured) |
| role_assignment_ids | Map of existing Resolver role-assignment keys to IDs |
| query_logging_policy_id | Query logging policy ID, or null |
| query_logging_vnet_link_id | Query logging policy VNet link ID, or null |
| query_logging_diagnostic_id | Policy diagnostic setting ID, or null |

## Additional static inbounds without replacing the primary

`additional_inbound_endpoints` is non-nullable and defaults to `{}`. An explicit
null uses that empty default. Existing consumers keep the singleton
`azurerm_private_dns_resolver_inbound_endpoint.this`, its name, subnet, allocation
method and the original `inbound_endpoint_id` / `inbound_endpoint_ip` outputs.
No resource is moved into a new collection and no state migration is needed.

Each map entry creates only
`azurerm_private_dns_resolver_inbound_endpoint.additional["<key>"]`, with one
Static IP configuration, the existing Resolver ID, its location and common tags.
The key identifies the Terraform address; `name` is the explicit Azure name.
Both additional outputs use those keys and contain only additional endpoints.

For the Shared migration, keep the primary dynamic at its existing `.68`
address and provision a separate static endpoint, for example:

```hcl
inbound_private_ip = null # Keep the historical allocation method.

additional_inbound_endpoints = {
  static = {
    name               = "in-dnspr-net-prod-gwc-static"
    subnet_id          = dependency.network_shared.outputs.subnet_ids["dns-inbound-static"]
    private_ip_address = "10.64.204.132"
  }
}
```

For this fictional example, the caller creates `10.64.204.128/28` in its VNet
and delegates it to `Microsoft.Network/dnsResolvers`. Each endpoint requires a
dedicated subnet between `/28` and `/24`; it cannot share that subnet with
another endpoint or another service. The module creates no subnet, NSG, route,
DNS link, forwarding rule or additional logging resource for these inbounds.

Validation enforces non-blank explicit names, name uniqueness (including the
historical name), valid IPv4, well-formed subnet IDs in `virtual_network_id`,
distinct subnets and no reuse of the primary inbound or current outbound subnet.
Name/subnet comparisons ignore case. At most four additional endpoints are
allowed: the historical inbound counts toward Azure's total limit of five.
Unknown network IDs defer validation until their values are available; existing
null outbound and logging options remain valid. Subnet prefix, delegation,
address availability and whether the IP is usable in that subnet must still be
checked by the caller; the module does not read Azure to discover them.

### Coexistence and cost

Review the consumer's saved plan: adding the `static` key must add only the
additional inbound and its output-map entries, retaining the primary and all
forwarding/logging resources. Test private/public/on-prem DNS against
`additional_inbound_endpoint_ips["static"]`, then migrate clients progressively.
The historical `inbound_endpoint_ip` continues to return `.68`; it must not be
substituted with `.132` to perform the cutover. This addition does not retire the
primary endpoint; that is a separate lifecycle decision after consumer migration.

Azure bills each inbound endpoint separately, at a monthly endpoint rate
prorated to hours if discontinued earlier. Keeping the primary plus one extra
means two billable inbound endpoints during coexistence. Use the current regional
[Azure DNS pricing](https://azure.microsoft.com/en-us/pricing/details/dns/) and
pricing calculator; adding an endpoint is not a free change to the existing one.

AzureRM 4.77 marks the IP configuration, subnet, private IP and allocation method
as `ForceNew`; the explicit endpoint name also requires replacement when changed.
Changing a created endpoint's subnet/IP is therefore not an in-place migration.
Removing a map key deletes that additional endpoint; renaming a key changes its
Terraform address. Keep keys/names stable and review plans before either action.
Do not convert the historical dynamic endpoint to Static as part of this rollout.
No `ignore_changes`, import, moved/removed block or protection change is added.

### Additional inbound tests

`tests/additional_inbounds.tftest.hcl` exercises the empty/null map, one/two/four
additional endpoints, primary `.68` versus additional `.132` outputs, common
tags/Resolver wiring, case-insensitive VNet matching, nullable outbound options,
and rejection of duplicate/primary names, duplicate/primary/outbound subnets,
bad/IPv6/null IPs, malformed/null IDs, another VNet, null entries and over-quota
maps. `tests/unknown_network.tftest.hcl` uses a Terraform-only fixture to leave
VNet/primary/additional subnet IDs unknown at plan time. Every run uses mocked
providers and `command = plan`. Existing query-logging, outbound/ruleset and
The consumer contract tests remain unchanged and run in the same suite.

The unknown-ID fixture's local module call has a test-scoped `CKV_TF_1`
annotation: it introduces no external module dependency, but Checkov otherwise
reports the existing Naming registry pin again under the fixture's new address.
The production module remains scanned; the repository baseline is unchanged.

Run the [offline tests](#offline-tests) below. No live plan/apply or state
migration is part of the module tests; the consumer validates the actual saved plan
and resolution before switching clients.

## Optional query logging

Configure this in the existing consumer unit, such as `30-dns/DNS-Resolver`:

```hcl
query_logging = {
  policy_name                 = "dnsp-shr-prod-gwc-queries"
  virtual_network_link_name   = "link-shr-prod-gwc-queries"
  diagnostic_setting_name     = "setByPolicy-LogAnalytics"
  log_analytics_workspace_id  = dependency.log_analytics.outputs.id
}
```

`policy_name`, `virtual_network_link_name` and the full LAW ARM ID are required.
Policy/link names are stable explicit names of 1-80 characters, using letters,
digits, underscores or hyphens and starting/ending with a letter or digit.
`diagnostic_setting_name` defaults to `setByPolicy-LogAnalytics` (including an
explicit null); a supplied name must not be empty or whitespace. No names are
derived from timestamps. The workspace is supplied, not created or discovered.

The policy and link inherit `location` and `local.common_tags`, including the
Resolver's existing CreatedOn timestamp. The policy's resource-group ID comes
from the existing Resolver ID, not the VNet's resource group. The only new VNet
link targets `virtual_network_id`; `ruleset_vnet_links` remain unrelated and
unchanged. Azure requires the policy and VNet to be in the same region and
permits only one policy association per VNet. Check for an existing association
before enabling this option; it does not replace or unlink another policy.

AzureRM 4.81 does not expose DNS Resolver Policy resources. AzAPI uses the stable
`Microsoft.Network/dnsResolverPolicies@2025-05-01` and
`Microsoft.Network/dnsResolverPolicies/virtualNetworkLinks@2025-05-01` APIs.
No provider is configured inside the module; configure AzureRM and AzAPI in the
consumer with the intended subscription/authentication. The module declares
AzAPI so normal dependency initialization is required even when the option is
disabled; null still creates no additional Azure resources.

The existing [DiagnosticSettings](../DiagnosticSettings/README.md) module writes
one diagnostic on the **policy**, never a logs diagnostic on the Resolver:

- `enabled_log.category_group = "allLogs"`, with no per-category entry.
- `log_analytics_destination_type = null`, leaving the destination type to the
  service. Do not force `Dedicated` or `AzureDiagnostics` for this resource type.
- No enabled metrics, no duplicate `AllMetrics` export to Log Analytics.
- The exact supplied workspace ID, with no implicit storage/Event Hub destination.

Microsoft currently documents `DnsResponse` as the policy log category and
`DNSQueryLogs` as its native table. This DNS-specific composition passes null
for the diagnostic destination type and leaves table selection to the service.
It does not change DiagnosticSettings' global default or add `ignore_changes`.
The `allLogs` category group also follows future category changes. Verify actual
log delivery and the persisted diagnostic settings in the target environment.

### Rules and evidence boundary

The policy body is just `properties = {}`. No security rules (Allow, Block,
Alert, Threat Intelligence), domain lists, VMs, agents, workspaces, RBAC grants
or flow logs are added. Resolver endpoints, IP allocation, DNS server settings,
routes, forwarding rules and `prevent_destroy` remain unchanged.

Microsoft's creation guide explicitly permits skipping DNS traffic rules and
configuring diagnostics before creating domain lists/rules. Its worked log
examples then use a traffic rule. Mock tests verify the rule-free library
configuration; consumers must verify log reception in their own environment.
If collection fails, check association, categories, destination and permissions.
Any additional traffic rule needs a separate review of its routing and billing
effects.

Enabling query logging does not require changing an existing endpoint's dynamic
IP allocation. Treat conversion to static allocation as a separate migration.

### Terraform ownership and Azure Policy

Built-in policy `dc1b5908-da05-4eed-a988-c5e32fdb682d`, version 1.0.0,
checks a diagnostic containing `categoryGroup = allLogs` and the destination
workspace. Set its **categoryGroup parameter to `allLogs`**: its default `audit`
currently checks/deploys an `allLogs` entry with enabled=false. The diagnostic
name default matches this definition, but a shared name alone does not coordinate
two writers. When Terraform owns the diagnostic, use an auditing policy effect;
do not run automatic remediations against the same diagnostic. This module does
not assign the governance policy, its identity, or remediation roles. The
built-in diagnostic policy does not create a Resolver Policy or a VNet link.

If any of these resources already exist, preserve their real names and review
declarative imports in the consumer before creating duplicates. Relative module
addresses are:

```text
azapi_resource.query_logging_policy[0]
azapi_resource.query_logging_vnet_link[0]
module.query_logging_diagnostics.azurerm_monitor_diagnostic_setting.this["this"]
```

No move of the existing Resolver/endpoints/rules is needed to enable logging.
The historical v0.2.55 RG migration section above is unrelated to this option.

### Removal and acceptance

Returning `query_logging` to null removes only the managed policy VNet link,
diagnostic and policy from desired configuration. The dependency graph removes
the link/diagnostic before their policy. Review that precise deletion set in the
consumer's saved plan: it must retain the Resolver, endpoints, forwarding
rules/ruleset links, lock and roles. Deleting the diagnostic stops future export;
it does not delete the destination workspace. Unmanaged associations or rules
added later to this policy need separate review before removing their parent.
This option is not a request to destroy the Resolver or disable its guardrails.

When adopting only the DNS destination-type change, review a saved consumer plan
for unrelated resource changes and verify the intended destination workspace.
Continue acceptance separately: compare private/public/on-prem resolution before
and after subsequent changes, inspect DNSQueryLogs reception and actual values of
`PrivateResolverEndpointId` (inbound/outbound), `DnsForwardingRulesetId` and
`DestinationIpAddress`. Caches and proxies limit attribution/visibility; do not
claim exhaustive coverage. Measure volume and `_BilledSize`/`_IsBillable` over a
representative period and use current regional pricing; export and ingestion
must not be assumed free. The library changes no table plan or retention.

### Offline tests

```console
terraform -chdir=modules/DnsResolver fmt -check -recursive
terraform -chdir=modules/DnsResolver init -backend=false
terraform -chdir=modules/DnsResolver validate
python scripts/test-connectivity-private-access.py --module DnsResolver
```

The existing shared mock-plan runner also checks this module: defaults and
explicit null, enabled logging, custom/null diagnostic name, disabling, the
minimal inbound-only Resolver and invalid inputs. It compares every historical
managed-resource configuration and output across the logging modes, allowing
only the three new addresses. All Terraform test runs use mocked providers and
`command = plan`; no Azure deployment, backend or state migration is performed.

The fixtures use fictional naming, forwarding configuration and dependency IDs.
AzureRM marks the destination type Optional+Computed: an unconfigured value is
unknown in a fresh mock plan, not proof of Azure's persisted null. The runner
checks that the composition forces neither `Dedicated` nor `AzureDiagnostics`.
Use the consumer's reviewed provider lockfile for its acceptance plan; offline
tests do not establish a no-change result for a deployed environment.

## References

- [Resolver and subnet restrictions](https://learn.microsoft.com/en-us/azure/dns/dns-private-resolver-overview#restrictions)
- [Static and dynamic endpoint addresses](https://learn.microsoft.com/en-us/azure/dns/private-resolver-endpoints-rulesets#static-and-dynamic-endpoint-ip-addresses)
- [AzureRM 4.77 inbound replacement semantics](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.77.0/internal/services/privatednsresolver/private_dns_resolver_inbound_endpoint_resource.go)
- [DNS Resolver Policy](https://learn.microsoft.com/azure/dns/dns-security-policy)
- [Create policies and diagnostic settings](https://learn.microsoft.com/azure/dns/dns-traffic-log-how-to)
- [Stable policy API](https://learn.microsoft.com/azure/templates/microsoft.network/2025-05-01/dnsresolverpolicies)
- [Stable VNet link API](https://learn.microsoft.com/azure/templates/microsoft.network/2025-05-01/dnsresolverpolicies/virtualnetworklinks)
- [Supported policy logs](https://learn.microsoft.com/azure/azure-monitor/reference/supported-logs/microsoft-network-dnsresolverpolicies-logs)
- [DNSQueryLogs schema](https://learn.microsoft.com/azure/azure-monitor/reference/tables/dnsquerylogs)
- [Built-in diagnostic policy](https://github.com/Azure/azure-policy/blob/master/built-in-policies/policyDefinitions/Monitoring/DS_LA_network-dnsresolverpolicies_DINE.json)

## Changelog — next global release

- Add optional static inbounds under independent stable keys, with dedicated-subnet/VNet/quota validation and separate ID/IP maps. Preserve the historical inbound, outputs, providers and query logging for migration by coexistence.
- Leave the DNS diagnostic destination type null, preserving the service-selected table behavior. Validate adoption with the consumer's provider versions, saved plan and log-delivery checks.
- Add opt-in query logging via a stable-API Resolver Policy/VNet link and canonical allLogs diagnostic; preserve existing Resolver resources, defaults, outputs and dynamic IP allocation.
