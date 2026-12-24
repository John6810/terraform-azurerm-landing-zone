# ApiManagement

Creates an Azure API Management service using the native
[`azurerm_api_management`](https://registry.terraform.io/providers/hashicorp/azurerm/5.16.0/docs/resources/api_management)
resource at the stable address `azurerm_api_management.this`.

The module owns the service, its native network settings and optional managed
identity attachment. It consumes an existing resource group and existing network
resources. APIs, products, policies, MCP publication, private endpoints, DNS,
diagnostics and role assignments have independent ownership. This is a service
primitive, not an application publication stack.

## Usage

```hcl
module "api_management" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/ApiManagement?ref=<published-sha>"

  resource_group_name  = "rg-app-nprd-gwc-portal"
  location             = "germanywestcentral"
  subscription_acronym = "app"
  environment          = "nprd"
  region_code          = "gwc"
  workload             = "portal"
  publisher_name       = "Example Organization"
  publisher_email      = "api-team@example.com"
  sku_name             = "StandardV2_1"

  virtual_network_type = "External"
  virtual_network_configuration = {
    subnet_id = var.apim_integration_subnet_id
  }
  identity = { type = "SystemAssigned" }
  tags     = { Environment = "NonProduction" }
}
```

Alternatively provide `name = "apim-example"` and omit the four naming inputs.
Generated names use the sibling `Naming` module.
Its APIM output is alphanumeric without separators: `apimappnprdgwcportal` for
the example above. Supply `name` to use an explicit hyphenated service name.
A runnable configuration shape is in [examples/standard-v2](examples/standard-v2).
Examples are for downstream consumers; do not deploy from this module library.

## Requirements and supported surface

| Dependency | Compatible constraint | Verified version |
| --- | --- | --- |
| Terraform | `>= 1.12.0` | `1.12.2` (CI version) |
| AzureRM | `~> 5.0` | `5.16.0` |
| Azure Verified Naming Utility | `0.3.0` through `../Naming` | `0.3.0` |
| Random | `>= 3.3.2`, transitive from Naming | `3.9.1` |

This revision requires AzureRM 5.x. The caller supplies provider
configuration and subscription selection. SKU/region capacity, subnet delegation,
RBAC and Azure Policy acceptance are consumer prerequisites, not mock-test results.

The module deliberately exposes the core service settings below. Additional
locations, custom domains, certificate uploads and portal customization are not
part of this initial interface. The provider removes sample APIs/products during
service creation. Legacy direct management REST access (`tenant_access`) is
disabled on classic tiers; the block is omitted on v2/Consumption, where AzureRM
rejects it even with `enabled = false`. ARM management remains available. No shared keys or whole-resource
objects are exported.

## Inputs

| Name | Type | Default | Purpose |
| --- | --- | --- | --- |
| `name` | `string` | `null` | Explicit service name; otherwise use Naming |
| `subscription_acronym` | `string` | `null` | Required for generated names |
| `environment` | `string` | `null` | Required for generated names |
| `region_code` | `string` | `null` | Required for generated names |
| `workload` | `string` | `null` | Required for generated names |
| `resource_group_name` | `string` | required | Existing resource group |
| `location` | `string` | required | Service region |
| `publisher_name` | `string` | required | Publisher/company name |
| `publisher_email` | `string` | required | Publisher contact address |
| `sku_name` | `string` | required | Native SKU/capacity, e.g. `StandardV2_1` |
| `public_network_access_enabled` | `bool` | `true` | Native public network access control |
| `virtual_network_type` | `string` | `"None"` | `None`, `External` or `Internal` |
| `virtual_network_configuration` | `object({ subnet_id = string })` | `null` | Existing subnet, required with External/Internal |
| `identity` | `object({ type = string, identity_ids = optional(set(string), []) })` | `null` | SystemAssigned, UserAssigned or combined identity |
| `public_ip_address_id` | `string` | `null` | Existing Standard IPv4 IP for classic Developer/Premium in a VNet |
| `zones` | `list(string)` | `[]` | Distinct zones for classic Premium only |
| `client_certificate_enabled` | `bool` | `false` | Consumption-only client certificate enforcement |
| `notification_sender_email` | `string` | `null` | Optional sender address |
| `min_api_version` | `string` | `null` | Minimum allowed management API version |
| `tags` | `map(string)` | `{}` | Service tags |

`sku_name` has no implicit cost/tier choice. `Consumption_0` and `Developer_1`
have fixed capacities; the other listed tiers require a positive capacity.
Service-side SKU limits and quotas still apply. Non-null defaults accept explicit
`null` as the default. An absent `identity` creates no managed identity; supplied
UAMI IDs must already exist. Granting that identity backend/Key Vault access is
the caller's responsibility.

## Network composition and private access

For Standard v2, `External` plus an existing subnet configures **outbound VNet
integration**, not private inbound access. The subnet must be dedicated to one
instance, delegated to `Microsoft.Web/serverFarms`, at least `/27` (Microsoft
recommends `/24`), associated with an NSG, and in the service's subscription and
region. The caller supplies DNS resolution, outbound Key Vault access and backend
routes. Standard v2 is listed in Germany West Central; capacity must be checked
for the target subscription. Classic Developer/Premium injection and Premium v2
have different networking prerequisites; do not reuse Standard v2 delegation or
classic management-port rules indiscriminately.

For private ingress, compose `../PrivateEndpoint` independently with
`resource_id = module.api_management.id`, `subresource_names = ["Gateway"]`,
`manage_private_dns_zone_group = true`, and the existing
`privatelink.azure-api.net` zone ID. Its subnet is separate from the delegated
integration subnet. Compose `../DiagnosticSettings` with the same service ID,
`logs = ["GatewayLogs"]` and a caller-owned Log Analytics workspace. Neither
resource is implicitly created here.

**Creation sequence:** Azure requires public access enabled when creating the
service. First create the service, then create/approve the PE and verify private
DNS/access, then set `public_network_access_enabled = false` in a subsequent
consumer plan. Keep the empty gateway unpublished during this initial public
window. An initial `false` is passed to AzureRM unchanged and Azure may reject it;
it is not a private bootstrap shortcut. The module neither suppresses drift on
this property nor patches it using AzAPI. On interruption, resume the current
phase from the existing state; do not recreate the service to advance a phase.

Only the gateway supports Private Link. `id`/`gateway_url` are resource outputs,
not evidence of `Approved`, `publicNetworkAccess=Disabled`, private DNS or API
authentication. Those checks, and any publication gate, belong to the consumer.

## Outputs

| Output | Description |
| --- | --- |
| `id`, `name` | Native service identity |
| `gateway_url`, `gateway_regional_url` | Default and regional gateway URLs |
| `management_api_url`, `developer_portal_url` | Service URLs; tier-dependent availability |
| `public_ip_addresses`, `private_ip_addresses` | Native service IPs; not separately managed PE IPs |
| `principal_id`, `tenant_id` | System-assigned identity identifiers, or null |

## Lifecycle and validation

The module follows the native AzureRM lifecycle without ignoring settings or
imposing a permanent destruction guard. Consumers can compose `ResourceLock`
when they require an Azure deletion lock. Renaming the service, changing the RG
or region, and some network-mode transitions can require replacement in AzureRM;
inspect the full consumer plan. This module introduces no migration for existing
consumers. To adopt an existing service, declare matching values and import its
ARM ID to `module.<name>.azurerm_api_management.this` in the consumer. Review any
differences, including disabling legacy tenant access, before applying.
The caller's AzureRM `features.api_management` settings govern soft-delete,
recovery and purge if a deliberate teardown is later authorized.

Tests mock all Azure operations. They cover default creation, repeated planning,
in-place tags/public-access updates, Naming, Standard v2 integration, classic
Premium networking, identities, Consumption and invalid input combinations.
They do not prove an Azure deployment, API authorization or private reachability.
The module passed all 26 tests with Terraform 1.12.2 and AzureRM 5.16.0.

Checkov's `CKV_AZURE_174` is explicitly waived on this service's initial public
default because Azure requires it during creation. The secure value remains
configurable and tested; this waiver does not certify a private deployment.
The existing exact-version Naming dependency retains the repository's
`CKV_TF_1` acceptance; the baseline adds only its new nested example address,
not a global skip or a new dependency acceptance.

```text
terraform init -backend=false -input=false
terraform fmt -check -recursive
terraform validate
terraform test
```

To inspect idempotence and replacement behavior at the action level, save the
synthetic verbose JSON test output outside the module and run:

```text
terraform test -json -verbose > <temporary-test-log.jsonl>
python tests/check_plan_actions.py <temporary-test-log.jsonl>
```

The checker requires the complete suite to pass and checks `no-op` for the second
plan and `update` (never replacement) for tags/public-access changes. It reads
only synthetic mock test output, never a consumer state or real plan.

## References

- [AzureRM resource documentation (5.16.0)](https://registry.terraform.io/providers/hashicorp/azurerm/5.16.0/docs/resources/api_management)
- [Inbound Private Endpoint and staged public-access closure](https://learn.microsoft.com/azure/api-management/private-endpoint)
- [V2 outbound VNet integration](https://learn.microsoft.com/azure/api-management/integrate-vnet-outbound)
- [V2 region availability](https://learn.microsoft.com/azure/api-management/api-management-region-availability)

## Changelog

Next global release: add the native API Management service primitive with Naming,
explicit SKU/capacity, network and identity inputs, outputs and offline tests.
