# vwan

Creates an Azure Virtual WAN with virtual hubs, VPN gateways, VPN sites, and site-to-site connections for multi-site hybrid connectivity.

## Usage

### Standalone

```hcl
module "vwan" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/vwan?ref=v0.2.17"
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/vwan"
}

inputs = {
  name                = "vwan-con-prod-gwc-01"
  location            = include.root.inputs.location
  resource_group_name = dependency.rg.outputs.name
  tags                = include.root.inputs.common_tags

  virtual_hubs = {
    gwc = {
      address_prefix = "10.64.200.0/23"
      vpn_gateway    = { scale_unit = 1 }
    }
  }
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |

## Inputs

### Virtual WAN Core

| Name | Type | Default | Required | Description |
|------|------|---------|----------|-------------|
| `name` | `string` | — | yes | Name of the Virtual WAN |
| `location` | `string` | — | yes | Azure region where resources will be created |
| `resource_group_name` | `string` | — | yes | Name of the resource group |
| `type` | `string` | `"Standard"` | no | Type of Virtual WAN (Basic or Standard) |
| `disable_vpn_encryption` | `bool` | `false` | no | Whether to disable VPN encryption for the Virtual WAN |
| `allow_branch_to_branch_traffic` | `bool` | `true` | no | Whether to allow branch-to-branch traffic through the Virtual WAN |
| `office365_local_breakout_category` | `string` | `"None"` | no | Office 365 local breakout category (None, Optimize, OptimizeAndAllow, All) |
| `tags` | `map(string)` | `{}` | no | Tags to apply to all resources |

### Virtual Hubs

| Name | Type | Default | Required | Description |
|------|------|---------|----------|-------------|
| `virtual_hubs` | `map(object)` | `{}` | no | Map of Virtual Hubs to create |
| `virtual_hub_connections` | `map(object)` | `{}` | no | Map of Virtual Hub VNet connections |
| `bgp_connections` | `map(object)` | `{}` | no | Map of Virtual Hub BGP connections (NVA peering) |

### VPN

| Name | Type | Default | Required | Description |
|------|------|---------|----------|-------------|
| `vpn_sites` | `map(object)` | `{}` | no | Map of VPN Sites to create |
| `vpn_connections` | `map(object)` | `{}` | no | Sensitive map of VPN Site connections. Each ordered `vpn_links` entry accepts either `shared_key` or an optional version-pinned `shared_key_key_vault_secret` reference. |
| `vpn_server_configurations` | `map(object)` | `{}` | no | Map of VPN Server Configurations (for Point-to-Site). Supports Certificate (`client_root_certificates`), Entra ID / AAD (`azure_active_directory_authentication`) and `vpn_protocols` (IkeV2 / OpenVPN). |
| `p2s_gateways` | `map(object)` | `{}` | no | Map of Point-to-Site VPN Gateways |

## Outputs

| Name | Description |
|------|-------------|
| `resource` | The complete Virtual WAN resource object |
| `virtual_wan_id` | ID of the Virtual WAN |
| `virtual_wan_name` | Name of the Virtual WAN |
| `virtual_hub_ids` | Map of Virtual Hub IDs |
| `virtual_hub_names` | Map of Virtual Hub names |
| `virtual_hub_default_route_table_ids` | Map of Virtual Hub default route table IDs |
| `virtual_hub_connection_ids` | Map of Virtual Hub Connection IDs |
| `vpn_gateway_ids` | Map of VPN Gateway IDs |
| `vpn_gateway_bgp_settings` | Map of VPN Gateway BGP settings |
| `vpn_gateway_public_ips` | Map of VPN Gateway public IP addresses (instance 0 and 1) |
| `express_route_gateway_ids` | Map of ExpressRoute Gateway IDs |
| `firewall_ids` | Map of Azure Firewall IDs |
| `firewall_private_ips` | Map of Azure Firewall private IP addresses |
| `vpn_server_configuration_ids` | Map of VPN Server Configuration IDs |
| `p2s_gateway_ids` | Map of Point-to-Site VPN Gateway IDs |
| `bgp_connection_ids` | Map of Virtual Hub BGP Connection IDs |
| `vpn_site_ids` | Map of VPN Site IDs |
| `vpn_connection_ids` | Map of VPN Connection IDs |

## Version-pinned VPN shared keys from Key Vault

Each `vpn_connections[*].vpn_links[*]` entry accepts this optional object:

```hcl
shared_key_key_vault_secret = {
  key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-con-prod-gwc-palo-edge/providers/Microsoft.KeyVault/vaults/kv-con-prod-gwc-edge"
  name         = "vpn-er-backup-isp-primary-psk"
  version      = "0123456789abcdef0123456789abcdef" # Illustrative metadata: replace with the approved real version.
}
```

The caller supplies only the vault ARM ID, secret name and exact version. The
object is null by default. It is mutually exclusive with an explicit
`shared_key`; when both are absent, the historical provider-managed key behavior
is retained. Empty connection maps and links without a reference create no
Key Vault data source. Existing explicit keys keep their existing behavior and
minimum length. Optional nulls are supported without evaluating `length(null)`.

The vault ID must identify a Key Vault resource, the secret name must contain
1-127 alphanumeric or hyphen characters, and the version must be a 32-character
hexadecimal identifier. Empty/incomplete references, `latest`, secret URLs and
versionless identifiers are rejected. The referenced value must meet the same
eight-character minimum as an explicit key. An invalid or unreadable reference
fails; it never falls back to an automatically generated VPN key.

`data.azurerm_key_vault_secret.vpn_shared_keys` reads only the requested secret
version for each referenced link. Its keys encode `[connection_key, link_index]`
as JSON tuples, independent of the PSK or selected version. The link index follows
the existing ordered `vpn_links` list and its matching site-link index; retain
that ordering. Two links referencing the same secret have independent read
addresses. No secret listing, write, renewal, vault, network or RBAC resource is
added. Initial generation/writing can use [KeyVault-Secrets](../KeyVault-Secrets/README.md)
in a separate consumer operation.

The addresses `azurerm_vpn_gateway_connection.connections["<connection_key>"]`,
connection names, outputs, routing, BGP and IPsec settings remain unchanged.
The existing BGP output keeps its keys and returned values; when the provider
omits its optional BGP block, ASN/peer weight are null instead of an index error.
Only addressing keys are declassified for `for_each`; the complete sensitive
connection object is never passed through `nonsensitive`. Both explicit and
Key Vault PSKs remain sensitive and are not exposed by any module output.

### Identity, network access and Terraform artifacts

AzureRM uses its already authenticated identity. That identity needs permission
to read the vault's ARM metadata and secret contents, for example **Key Vault
Secrets User** on a vault using Azure RBAC. A legacy access-policy vault needs
the equivalent secret `Get` permission. This feature grants no permissions.

For a private vault, the Terraform agent needs an approved private endpoint,
DNS resolving the vault hostname to its private IP and a permitted HTTPS path
to that endpoint. Authentication alone does not provide this network access.
The module configures no Private Endpoint, DNS, firewall, routing or NSG rule.

Sensitive marking masks normal Terraform display; it does not remove secret
values from Terraform state or saved plans. Secure their storage, access and
retention. Raw/JSON plan or state exports and provider debug logs can disclose
values and must not be published as ordinary CI artifacts. The module adds no
secret output, CLI secret read, `run_cmd` or external provider.

### Coordinated Azure/CPE rotation

Creating a newer Key Vault version alone does not select it for this module.
The data source always receives the pinned `version`; it does not read latest.
Likewise, secret expiration alone does not rotate either VPN endpoint. Key Vault
is not a native synchronization mechanism between the two IPsec peers.

Agree a rotation window and the new value with the network team, create and
validate a new secret version separately, then update the consumer's version
metadata. Review the plan and coordinate the Azure-side change with the same
PSK on the CPE. Verify both tunnels and routing before retiring the previous
version. Keep an agreed rollback to the previous version/CPE configuration.
No CPE configuration or Azure deployment is performed from this module repository.

### Offline verification

Run `terraform fmt -check -recursive`, `terraform init -backend=false`,
`terraform validate` and `terraform test` in `modules/vwan`.
`tests/key_vault_psk.tftest.hcl` covers empty/default maps, existing explicit and
omitted keys, null references, exact version selection, an unselected newer
default, explicit rotation, multiple connections/links, sensitive propagation,
invalid metadata/double sources and an empty retrieved value. Tests use mocked
providers and `command = plan`, with no real secret or Azure access. Existing
`tests/basic.tftest.hcl` scenarios are retained.

## References

- [Key Vault identifiers and versions](https://learn.microsoft.com/azure/key-vault/general/about-keys-secrets-certificates)
- [Key Vault read permissions](https://learn.microsoft.com/azure/key-vault/general/rbac-guide)
- [Private Key Vault connectivity](https://learn.microsoft.com/azure/key-vault/general/private-link-service)
- [Virtual WAN site-to-site configuration](https://learn.microsoft.com/azure/virtual-wan/virtual-wan-site-to-site-portal)
- [AzureRM Key Vault secret data source](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/key_vault_secret)

## Changelog — next global release

- Add opt-in, version-pinned Key Vault PSK reads per VPN link, with exclusive-source validation and sensitive propagation. Preserve existing connection addresses, link ordering, routing/BGP/IPsec, outputs and provider constraints.
- Guard absent optional provider BGP settings in the existing gateway output, retaining its shape and known values.
