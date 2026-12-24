# PrivateDnsZones

Deploys the full set of Azure Private Link Private DNS Zones using the official AVM pattern module (`Azure/avm-ptn-network-private-link-private-dns-zones/azurerm`). Optionally links all zones to one or more virtual networks. The resource group must be caller-provided (v0.2.9+).

`virtual_network_links` remains the map of default links applied to **all** zones.
`additional_virtual_network_links` adds links only to selected existing zones,
without changing the AVM composition, version, zone addresses or default links.

## Usage

### Standalone

```hcl
module "dns_rg" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/ResourceGroup?ref=v0.2.9"

  subscription_acronym = "con"
  environment          = "prod"
  region_code          = "gwc"
  location             = "germanywestcentral"
  workload             = "plink-dns"
  tags                 = { Environment = "Production" }
}

module "private_dns_zones" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/PrivateDnsZones?ref=v0.2.9"

  location             = "germanywestcentral"
  resource_group_name  = module.dns_rg.name
  resource_group_id    = module.dns_rg.id

  virtual_network_links = {
    hub = {
      virtual_network_resource_id = "/subscriptions/.../virtualNetworks/vnet-con-prod-gwc-hub"
      # Fallback to internet: when an authoritative NXDOMAIN is returned for a
      # private-link zone, retry public recursion. Safe to set globally.
      resolution_policy = "NxDomainRedirect"
    }
    spoke-api = {
      virtual_network_resource_id = "/subscriptions/.../virtualNetworks/vnet-api-prod-gwc-spoke"
    }
  }

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/PrivateDnsZones"
}

inputs = {
  location            = include.root.inputs.location
  resource_group_name = dependency.dns_rg.outputs.name
  resource_group_id   = dependency.dns_rg.outputs.id

  virtual_network_links = {
    hub = {
      virtual_network_resource_id = dependency.hub_vnet.outputs.id
    }
  }

  tags = include.root.inputs.common_tags
}
```

### Link only the Key Vault zone to a second VNet

Keep the existing Shared entry in `virtual_network_links` exactly as configured.
Add the following input in the same consumer directory/state. The example VNet
ID is fictitious; callers normally obtain it from a network dependency.

```hcl
additional_virtual_network_links = {
  azure_key_vault = {
    nva = {
      virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-network/providers/Microsoft.Network/virtualNetworks/vnet-example-nva"
      resolution_policy           = "NxDomainRedirect"
    }
  }
}
```

The complete new input type is:

```hcl
map(map(object({
  virtual_network_resource_id = string
  resolution_policy           = optional(string, "Default")
})))
```

It defaults to `{}` and is non-nullable (`null` also selects the empty default).
Outer keys must be present in `private_dns_zone_resource_ids`, for example
`azure_key_vault`; they are logical AVM keys, not DNS zone names. Inner keys are
stable link identifiers using letters, digits, underscores or hyphens. Null
zone maps/links, invalid VNet IDs, unknown zones and invalid policies are rejected.
Link keys and VNet IDs must be distinct within each zone, including the default
links (case-insensitive). A default link cannot be overridden through this input.

The example adds exactly:

```text
azapi_resource.additional_virtual_network_link["azure_key_vault/nva"]
```

Its Azure name is `vnet_link-azure_key_vault-nva`, registration is always disabled,
and its parent is `private_dns_zone_resource_ids["azure_key_vault"]` from the
existing AVM. The Shared link remains at:

```text
module.private_dns_zones.module.avm_res_network_privatednszone["azure_key_vault"].module.virtual_network_links["shared"].azapi_resource.private_dns_zone_network_link
```

Its existing name `vnet_link-azure_key_vault-shared` and resolution policy are
preserved. No other zone is linked to NVA. The new `for_each` keys depend only
on input map keys; the zone and VNet IDs may be unknown in the first plan.

The AVM's per-zone input operates on catalog keys **before** its custom iterator
expands zones such as `azure_static_web_apps_partitioned_1`. This wrapper accepts
the final keys already exposed to consumers, so additional links use a separate
AzAPI child instead of changing the AVM composition or reproducing its catalog.
No zone is created, duplicated or adopted by this input, and no existing state
address needs a move or import. An already existing additional link must be
imported to the new child address before Terraform takes ownership; removing an
entry requests deletion of that link and can interrupt DNS resolution for its VNet.

The child uses the stable `Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01`
API through the existing AzAPI provider constraint. `resolution_policy` accepts
`Default` (also used when omitted/null) or `NxDomainRedirect`. Use
`NxDomainRedirect` only for Private Link-capable zones; it enables public DNS
fallback on NXDOMAIN, not network access or a firewall exception.

For an Application Gateway using a Key Vault private endpoint, Microsoft requires
the Key Vault private zone containing the vault's record to be linked to the
gateway VNet. A PE located in Shared does not establish that NVA link. This
module adds only the DNS link: DNS servers, peering, routes, NSGs, records and
application readiness remain consumer-owned. `WafStack` and
`ApplicationGatewayManaged` do not change for this addition.

References: [Application Gateway and Key Vault private DNS](https://learn.microsoft.com/en-us/azure/application-gateway/key-vault-certs),
[virtual network link API](https://learn.microsoft.com/en-us/azure/templates/microsoft.network/2024-06-01/privatednszones/virtualnetworklinks),
[DNS fallback](https://learn.microsoft.com/en-us/azure/dns/private-dns-fallback).

## Breaking changes (v0.2.9)

PrivateDnsZones no longer creates its own resource group. Callers must now supply `resource_group_name` AND `resource_group_id` (the latter is wired as `parent_id` to the underlying AVM ptn module).

### Migration recipe for callers upgrading from v0.2.8 or earlier

If your previous deployment had this module create the RG (the default behavior in v0.2.8 and earlier), follow this 3-step recipe to avoid destroying the existing RG and the ~60 DNS zones beneath it:

1. **Move RG ownership to your root config.** Add a `module "dns_rg" { source = "../ResourceGroup" ... }` (or equivalent) to your root. Pass it the SAME name the module previously generated.

2. **Add a `removed` block in your root config** to release the RG from PrivateDnsZones state without destroying it Azure-side:

   ```hcl
   removed {
     from = module.private_dns_zones.azurerm_resource_group.this
     lifecycle {
       destroy = false
     }
   }
   ```

3. **Run `terraform state mv`** to move the RG into the new owner's state path:

   ```bash
   terraform state mv \
     module.private_dns_zones.azurerm_resource_group.this \
     module.dns_rg.azurerm_resource_group.this
   ```

4. **Pass the new RG to PrivateDnsZones**:

   ```hcl
   module "private_dns_zones" {
     source              = "..."
     resource_group_name = module.dns_rg.name
     resource_group_id   = module.dns_rg.id
     # other args...
   }
   ```

The ~60 DNS zones beneath the RG continue to live under the AVM ptn module's address path and are NOT affected by the RG ownership transfer (they reference the RG by `parent_id`, not by Terraform resource address).

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | `>= 4.0, < 6.0` |
| time | >= 0.9 |
| azapi | ~> 2.4 (unchanged) |

### Adopting AzureRM 5

The caller selects the AzureRM major for its Terraform root. An existing v4
lock satisfies this module. To pilot v5, compare two plans for the same
Terragrunt unit and backend using the same inputs. Keep the AVM module version
and the other provider selections fixed so that the comparison isolates AzureRM.
Check the caller's generated provider configuration and all transitive provider
constraints. AzureRM v5 disables automatic resource provider registration by default, so
verify that `Microsoft.Network` is already registered in the target subscription.
See the [AzureRM v5 migration guide](https://registry.terraform.io/providers/hashicorp/azurerm/5.16.0/docs/guides/5.0-upgrade-guide).

For a provider-only change, expect identical zone and VNet-link addresses,
DNS registration and resolution policies, and both outputs. Review any plan
that creates, deletes or replaces an existing zone or link before adoption.

### DNS catalogue upgrade from AVM 0.23.3 to 0.24.0

This wrapper uses the AVM's default catalogue. Version `0.24.0` adds two zones:

| Output key in `private_dns_zone_resource_ids` | DNS zone |
| --- | --- |
| `azure_event_hubs_partitioned` | `privatelink.eventhubs.azure.net` |
| `azure_service_bus_partitioned` | `privatelink.servicebus.azure.net` |

The existing `azure_service_hub` entry keeps `privatelink.servicebus.windows.net`.
When upgrading from `0.23.3`, expect both zones and one new link per zone for
each entry in `virtual_network_links`. With one Shared VNet and no locks, the
plan also creates two Terraform `time_sleep` resources for future lock removal.
Existing zone IDs, links and the resource group output should be stable.
Review the caller's plan for existing resources scheduled for replacement or deletion.

The earlier constraint `~> 0.23` already allowed `0.24.0`. A caller already
using that catalogue should see no catalogue changes from raising the minimum
to `~> 0.24`. [Upstream release notes](https://github.com/Azure/terraform-azurerm-avm-ptn-network-private-link-private-dns-zones/releases/tag/v0.24.0)

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Existing resource group name (caller-provided). PrivateDnsZones v0.2.9 no longer creates the RG. | `string` | -- | Yes |
| resource_group_id | Existing resource group resource ID (caller-provided). Wired as `parent_id` to the AVM ptn module. | `string` | -- | Yes |
| tags | Tags | `map(string)` | `{}` | No |
| virtual_network_links | VNets to link to all DNS zones. Key = logical name; `virtual_network_resource_id` (required); `resolution_policy` (optional) = `Default` \| `NxDomainRedirect`. | `map(object({ virtual_network_resource_id = string, resolution_policy = optional(string) }))` | `{}` | No |
| additional_virtual_network_links | Extra links to selected existing output zone keys only. No default-link override; registration disabled. | `map(map(object({ virtual_network_resource_id = string, resolution_policy = optional(string, "Default") })))` | `{}` | No |
| lock | Optional management lock (CanNotDelete or ReadOnly). | `object({ kind = string, name = optional(string) })` | `null` | No |

## Outputs

| Name | Description |
|------|-------------|
| resource_group_name | The DNS resource group name (passed through from caller) |
| private_dns_zone_resource_ids | Map of final AVM zone keys (e.g. `azure_key_vault`) to their resource IDs; existing output unchanged |

## Fallback to internet (`resolution_policy = "NxDomainRedirect"`)

Set `resolution_policy = "NxDomainRedirect"` on a VNet link to enable Azure's native **fallback to internet** for private-link zones. When a workload forwards on-prem/Azure DNS queries for a public domain (e.g. `database.windows.net`, `vault.azure.net`) into a VNet linked to these zones, and the linked private zone returns an authoritative **NXDOMAIN** (because the queried private endpoint is owned by a different tenant/VNet), the Azure recursive resolver retries **public** recursion instead of failing.

- Values: `Default` (no fallback) or `NxDomainRedirect` (fallback to internet). Per-link, optional; omit to keep the platform default.
- The AVM used by this module (`~> 0.24`) targets Microsoft.Network API `2024-06-01`, which supports the per-link resolution policy.
- The AVM module applies a non-`Default` policy **only to zones that actually support Private Link**; zones that don't support it silently ignore the setting, so a blanket `NxDomainRedirect` across all links is safe.
- Reference: [Fallback to internet for Azure Private DNS zones](https://learn.microsoft.com/azure/dns/private-dns-fallback).

## Offline tests

```sh
cd modules/PrivateDnsZones
terraform fmt -check -recursive .
terraform init -backend=false
terraform validate
python tests/check_contract.py
```

The CI runs this gate for PrivateDnsZones, including changes under its tests.
It checks the resolved AzureRM version and runs the contract on both supported
majors. The second run initializes an isolated copy with a major constraint in
the test caller. The module under test uses its published provider range.
It executes `terraform test -json -verbose` with mocked providers and compares
complete resource plans against a frozen copy of the module published at
`ba864abaca05cc773c909907c57b778c6d5125e9`. That fixture uses AVM `0.23.3`.
The upgrade test seeds its mock state and plans the current catalogue against
it, checking every old resource and both outputs. Default, explicit empty
and null inputs must give identical current plans. A separate mock state checks
that adding one zone-specific link creates exactly that link. Expanded zone keys, unknown
zone/VNet IDs, invalid inputs and the three original tests are also covered.

These tests neither contact Azure nor use a consumer state. They check Terraform
attributes and changes, not live name resolution. Platform must review its real
plan for one link creation and no existing-resource changes before deployment.

## Changelog — next global release

- Raise the DNS catalogue AVM minimum to `0.24.0`. Callers upgrading from
  `0.23.3` gain the two partitioned Event Hubs and Service Bus zones and their
  configured default VNet links.
- Add opt-in `additional_virtual_network_links` for selected existing AVM output
  zone keys, with explicit resolution policy and registration disabled.
- Support AzureRM 4.x and 5.x. The contract suite covers both provider majors.
- Preserve all existing zones, Shared/default links, outputs and the AVM version
  constraint. No state migration for the new Key Vault/NVA link.
- Add offline legacy-plan and mock-state transition tests to the normal CI.
