# PrivateEndpoint

Creates one or more Azure Private Endpoints to securely connect PaaS services (Key Vault, Storage, ACR, SQL, etc.) to a private virtual network subnet. Supports static IP, custom NIC names, and DNS zone groups.

## Usage

### Standalone

```hcl
module "private_endpoint" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/PrivateEndpoint?ref=PrivateEndpoint/v1.0.0"

  location            = "germanywestcentral"
  resource_group_name = "rg-api-prod-gwc-aks"
  subnet_id           = "/subscriptions/.../subnets/snet-api-prod-gwc-pe"

  private_endpoints = {
    acr = {
      name              = "pep-api-prod-gwc-acr-001"
      resource_id       = "/subscriptions/.../registries/crapiprodgwc001"
      subresource_names = ["registry"]
      private_dns_zone_group = {
        private_dns_zone_ids = ["/subscriptions/.../privateDnsZones/privatelink.azurecr.io"]
      }
    }
    kv = {
      name               = "pep-api-prod-gwc-kv-001"
      resource_id        = "/subscriptions/.../vaults/kv-api-prod-gwc-apim"
      subresource_names  = ["vault"]
      private_ip_address = "10.64.2.10"
    }
  }

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/PrivateEndpoint"
}

inputs = {
  location            = include.root.inputs.location
  resource_group_name = dependency.rg.outputs.name
  subnet_id           = dependency.subnet.outputs.subnet_ids["snet-api-prod-gwc-pe"]

  private_endpoints = {
    acr = {
      name              = "pep-api-prod-gwc-acr-001"
      resource_id       = dependency.acr.outputs.id
      subresource_names = ["registry"]
    }
  }

  tags = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | `>= 4.0, < 6.0` |
| azapi | ~> 2.10 |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Resource group name | `string` | -- | Yes |
| subnet_id | Subnet ID for deploying PEs | `string` | -- | Yes |
| private_endpoints | Map of PE configurations. Key is arbitrary. | `map(object({...}))` | -- | Yes |
| tags | Common tags for all PEs | `map(string)` | `{}` | No |

### Private Endpoint Object

| Field | Type | Required | Default | Description |
|-------|------|----------|---------|-------------|
| name | `string` | Yes | -- | Private Endpoint name |
| resource_id | `string` | Yes | -- | Target Azure resource ID |
| subresource_names | `list(string)` | Yes | -- | Subresources (e.g. `["vault"]`, `["blob"]`, `["registry"]`) |
| is_manual_connection | `bool` | No | `false` | Manual connection requiring approval |
| request_message | `string` | No | -- | Message for manual connections (required if manual) |
| private_ip_address | `string` | No | -- | Static private IP |
| member_name | `string` | No | `"default"` | Member name for IP config |
| custom_network_interface_name | `string` | No | -- | Custom NIC name |
| private_dns_zone_group | `object` | No | -- | DNS zone group (name + zone IDs) |
| manage_private_dns_zone_group | `bool` | No | `false` | Opt in to continuous DNS management by a separate AzAPI child. Explicit null uses false. |
| tags | `map(string)` | No | `{}` | Endpoint-specific tags |

## Outputs

| Name | Description |
|------|-------------|
| resources | Map of key => complete PE resource object |
| ids | Map of key => PE ID |
| private_ip_addresses | Map of key => private IP address |
| private_dns_zone_group_ids | Map of endpoint key => managed DNS child ID; excludes legacy/Policy endpoints and null groups |

## Progressive DNS ownership

`manage_private_dns_zone_group` is per endpoint and defaults to `false`, preserving
the historical behavior. The existing `azurerm_private_endpoint.this["<key>"]`
address and `ignore_changes = [private_dns_zone_group]` remain in every mode.

| Mode | Group input | Behavior |
|------|-------------|----------|
| `false` (default, including explicit null) | null | PE only; Policy/external automation can manage DNS. |
| `false` | object | Inline DNS at initial PE creation; subsequent DNS changes remain ignored as before. |
| `true` | null | PE only, without an inline group or managed child. |
| `true` | object | Separate `azapi_resource.private_dns_zone_group["<key>"]`; no inline group. Subsequent group changes are managed through the child. |

The child uses `Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01`
with the existing PE as `parent_id`. The group name and zone IDs come from the
existing `private_dns_zone_group` object (`name` still defaults to `default`).
Configuration names use each zone ID's final name segment, matching AzureRM
4.80.0's inline naming, and configurations are sorted by zone ID for stable order.
In managed mode, a non-null group requires one to five zone IDs with distinct
zone names. These checks do not change legacy-mode validation.

Configure/inherit AzAPI in the caller with the intended tenant and authorization,
alongside AzureRM. There is no provider configuration embedded in this module.
Existing destinations, DNS zones, links and network access are caller-owned.

For example, in the existing Terraform module call or Terragrunt `inputs`:

```hcl
private_endpoints = {
  connectivity_vault = {
    name                          = "pe-kv-net-prod-gwc-edge"
    resource_id                   = "/subscriptions/<subscription-id>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge"
    subresource_names             = ["vault"]
    manage_private_dns_zone_group = true
    private_dns_zone_group        = null
  }
}
```

After the PE-only phase, change only that entry's group input:

```hcl
private_dns_zone_group = {
  name = "default"
  private_dns_zone_ids = [
    "/subscriptions/<dns-subscription-id>/resourceGroups/<dns-rg>/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
  ]
}
```

That adds the DNS child without changing PE arguments. Later zone changes also
target the child; no PE duplication, address move or replacement trigger is
introduced. Platform must verify actual plans against its existing state before
each phase. Mock plans compare configuration; they cannot prove Azure DNS
resolution, Policy behavior or a no-replacement plan against live state.

### Adopting an existing group

Azure supports one DNS zone group per PE. Identify its actual name, zones and
configuration names before adoption. Coordinate Policy/external ownership so
that two controllers do not write the same group. This module does not create
Policy exemptions or discover/import an existing group automatically.

With managed mode enabled and the existing group configured, the consumer can
use a declarative import at the stable child address:

```hcl
import {
  to = module.private_endpoint.azapi_resource.private_dns_zone_group["connectivity_vault"]
  id = "/subscriptions/<subscription-id>/resourceGroups/<pe-rg>/providers/Microsoft.Network/privateEndpoints/<existing-pe-name>/privateDnsZoneGroups/<existing-group-name>?api-version=2024-05-01"
}
```

Preserve the real consumer module label and key. The group's configuration names
must match the zone-name convention above for an adoption without configuration
renames. Policy-created groups can use other names: inspect the imported plan
and coordinate that difference rather than claiming a no-op. No import or state
operation is executed by Modules.

**DNS deletion risk:** setting the group to null, disabling managed ownership,
removing the endpoint key or changing the group name can destroy the managed
child. Changing zone IDs can remove/retarget its DNS records. An unchanged PE
does not make those DNS changes harmless. Returning to `false` is not a safe
automatic handoff to Policy; coordinate ownership and state separately in the
consumer. Review the DNS impact before applying any removal or replacement.

References: [private DNS zone group model and limits](https://learn.microsoft.com/azure/private-link/private-endpoint-dns-integration#private-dns-zone-group),
[2024-05-01 child schema](https://learn.microsoft.com/azure/templates/microsoft.network/2024-05-01/privateendpoints/privatednszonegroups).

## Verification

Tests use mocked AzureRM/AzAPI providers and `command = plan` only. The CI test
entry point also compares complete managed-resource plans: default/false/null
legacy behavior is identical, attaching DNS adds only the child, and changing
zone IDs changes only that child's body. This does not simulate an import or
replace Platform's real state-aware plans.

From this module directory after backend-free initialization and validation:

```text
python ../../scripts/test-connectivity-private-access.py --module PrivateEndpoint
```

Verified locally with Terraform 1.12.2, AzureRM 4.80.0 and AzAPI 2.10.0.

## Changelog — next global release

- Add opt-in DNS child management per endpoint, allowing PE-first creation and
  subsequent DNS attachment while preserving historical PE addresses/defaults.
