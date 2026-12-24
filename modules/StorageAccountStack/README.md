# StorageAccountStack

Composes a **Storage Account** + one or more **Private Endpoints** by wiring the canonical sibling modules [`../StorageAccount`](../StorageAccount) and [`../PrivateEndpoint`](../PrivateEndpoint) — the same composition pattern as [`KeyVaultStack`](../KeyVaultStack).

The Resource Group is **caller-provided** (`resource_group_name`); this Stack does not create its own RG — typically wired from a `../ResourceGroup` module instance in the consumer's Terragrunt config.

## What it deploys

| Resource | Via |
|---|---|
| Storage Account (secure-by-default: TLS 1.2, public access off, infra encryption, no shared keys) | `../StorageAccount` |
| Containers / file shares / CMK / Azure Files auth / firewall / RBAC / lock | `../StorageAccount` (forwarded inputs) |
| One Private Endpoint **per Storage sub-resource** (`blob`, `file`, `queue`, `table`, `web`, `dfs`, + `*_secondary`) | `../PrivateEndpoint` |
| Optional Terraform-managed private DNS zone group per PE | `../PrivateEndpoint` (AzAPI child, explicit opt-in) |

> Azure requires **a separate Private Endpoint per sub-resource**, each resolving via its own private DNS zone (`privatelink.blob.core.windows.net`, `privatelink.file.core.windows.net`, …). The `private_endpoints` map is therefore keyed by sub-resource. If you create a `dfs` (Data Lake) PE, also create a `blob` PE — some operations redirect between them.

## Usage

### Standalone — blob + file Private Endpoints

```hcl
module "storage_stack" {
  source = "../StorageAccountStack"

  subscription_acronym = "api"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "data"
  location             = "germanywestcentral"
  resource_group_name  = "rg-api-prod-gwc-data"

  subnet_id = "/subscriptions/.../virtualNetworks/vnet-1/subnets/snet-pe"

  account_tier             = "Standard"
  account_replication_type = "ZRS"

  containers = {
    tfstate = { name = "tfstate" }
  }

  private_endpoints = {
    blob = {
      manage_private_dns_zone_group = true
      private_dns_zone_ids          = ["/subscriptions/.../resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"]
    }
    file = {
      manage_private_dns_zone_group = true
      private_dns_zone_ids          = ["/subscriptions/.../resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.file.core.windows.net"]
    }
  }

  lock = { kind = "CanNotDelete" }
  tags = { Environment = "Production" }
}
```

### Single blob endpoint (default)

`private_endpoints` defaults to `{ blob = {} }` — a single blob Private Endpoint with DNS wired out-of-band (e.g. by an ALZ DINE policy). Set `private_endpoints = {}` to create **no** Private Endpoint.

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/StorageAccountStack"
}

inputs = {
  subscription_acronym = include.sub.locals.subscription_acronym
  environment          = include.root.inputs.environment
  region_code          = include.root.inputs.region_code
  workload             = "data"
  location             = include.root.inputs.location
  resource_group_name  = dependency.rg.outputs.name
  subnet_id            = dependency.net.outputs.pe_subnet_id

  private_endpoints = {
    blob = {
      manage_private_dns_zone_group = true
      private_dns_zone_group_name   = "default"
      private_dns_zone_ids          = [dependency.dns.outputs.blob_zone_id]
    }
  }

  tags = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | `>= 4.9, < 6.0` |
| azapi | ~> 2.10 (canonical PrivateEndpoint child) |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| subscription_acronym | Subscription acronym (e.g. api, mgm) | `string` | -- | Yes |
| environment | Environment (e.g. prod, nprd) | `string` | -- | Yes |
| region_code | Region code (e.g. gwc, weu) | `string` | -- | Yes |
| workload | Workload suffix (lowercase alphanumeric, no hyphens) | `string` | -- | Yes |
| name | Explicit Storage Account name override (3-24 lowercase alphanumeric) | `string` | `null` | No |
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Resource group name (caller-provided) | `string` | -- | Yes |
| subnet_id | Subnet ID; required when the endpoint map is nonempty | `string` | `null` | Conditional |
| private_endpoints | Map keyed by Storage sub-resource; per-entry DNS ownership/name/IDs, static IP, NIC/name/RG and tags (see below) | `map(object({...}))` | `{ blob = {} }` | No |
| account_tier | Standard or Premium | `string` | `"Standard"` | No |
| account_replication_type | LRS/GRS/RAGRS/ZRS/GZRS/RAGZRS | `string` | `"ZRS"` | No |
| account_kind | StorageV2/BlobStorage/BlockBlobStorage/FileStorage | `string` | `"StorageV2"` | No |
| public_network_access_enabled | Allow public network access | `bool` | `false` | No |
| shared_access_key_enabled | Allow account keys / connection strings | `bool` | `false` | No |
| default_to_oauth_authentication | Default portal/CLI to AAD OAuth | `bool` | `true` | No |
| cross_tenant_replication_enabled | Allow cross-tenant object replication | `bool` | `false` | No |
| infrastructure_encryption_enabled | Double (infra-level) encryption — immutable | `bool` | `true` | No |
| local_user_enabled | Enable local users (SFTP/NFS) | `bool` | `false` | No |
| customer_managed_key | CMK (`key_vault_key_id` + `user_assigned_identity_id`) | `object` | `null` | No |
| identity_type | SystemAssigned / UserAssigned / both | `string` | `null` | No |
| identity_ids | UAMI resource IDs | `set(string)` | `[]` | No |
| blob_delete_retention_days | Deleted-blob retention (1-365) | `number` | `30` | No |
| container_delete_retention_days | Deleted-container retention (1-365) | `number` | `30` | No |
| blob_versioning_enabled | Enable blob versioning | `bool` | `false` | No |
| blob_change_feed_enabled | Enable blob change feed | `bool` | `false` | No |
| blob_last_access_time_enabled | Track blob last-access time | `bool` | `false` | No |
| containers | Map of containers to create | `map(object({...}))` | `{}` | No |
| file_shares | Map of file shares to create | `map(object({...}))` | `{}` | No |
| azure_files_authentication | Identity-based auth for Azure Files | `object` | `null` | No |
| network_rules | Storage firewall rules | `object` | `null` | No |
| sas_policy | SAS expiration policy | `object` | `null` | No |
| role_assignments | Map of role assignments on the Storage Account | `map(object({...}))` | `{}` | No |
| lock | Management lock (CanNotDelete/ReadOnly) | `object({ kind = string, name = optional(string) })` | `null` | No |
| tags | Tags applied to all resources | `map(string)` | `{}` | No |

## Outputs

| Name | Description |
|------|-------------|
| id | Storage Account ID |
| resource | Complete `module.storage.resource` object, sensitive (same contract as StorageAccount) |
| queue_logging | Managed Queue Analytics logging settings from the storage module, or null |
| name | Storage Account name |
| primary_blob_endpoint | Primary blob endpoint URL |
| primary_file_endpoint | Primary Azure Files endpoint URL |
| primary_access_key | Primary access key (sensitive; empty when shared keys disabled) |
| containers | Map of container key => { id, name } |
| file_shares | Map of file share key => { id, name, url } |
| private_endpoint_ids | Map of sub-resource => Private Endpoint resource ID |
| private_endpoint_ip_addresses | Map of sub-resource => Private Endpoint private IP |

## Notes

- **Connect via the public hostname.** Clients should use `<account>.blob.core.windows.net` (not the `privatelink` subdomain) — DNS resolves it to the private IP inside the VNet.
- **Coherent with KeyVaultStack.** Same shape: caller-provided RG, single `{acr}-{env}-{region}` prefix, leaf inputs forwarded, PE composed via `../PrivateEndpoint`. The one difference is `private_endpoints` is a map keyed by sub-resource (Storage exposes several; Key Vault has only `vault`).

## Existing backend adoption and bootstrap

Additional optional inputs preserve existing defaults:

| Input | Default | Purpose |
|---|---|---|
| `private_endpoints[*].name` | computed existing convention | Preserve an existing PE name |
| `private_endpoints[*].resource_group_name` | account RG | PE in a separate network RG |
| `private_endpoints[*].tags` | `{}` | Per-PE tags |
| `storage_account_tags` | `{}` | Account tags overriding common tags |
| `private_endpoint_tags` | `{}` | PE tags overriding common tags, before per-entry tags |
| `queue_logging_enabled` | `true` | Forward the StorageAccount default explicitly |
| `queue_logging_retention_days` | `10` | Forward Queue Analytics retention |
| `subnet_id` | `null` | Allowed only with `private_endpoints = {}` |

The default endpoint map remains `{ blob = {} }`, so an omitted subnet with
default endpoints is still rejected. Bootstrap explicitly selects an empty
map, then adds PEs once network/DNS are ready. Existing NIC names, static IPs
and zone IDs continue to pass through unchanged. No new subnet placeholder.

The child `StorageAccount` and each child `PrivateEndpoint` stamp their own
CreatedOn from their own `time_static.time`. Preserve the two original
timestamps when consolidating Management's account and blob-PE states; the
wrapper timestamp is not a substitute. See the full address map and staged
backend procedure in [Management adoption](../../docs/management-module-adoption.md).

The `resource` output forwards the complete leaf object with `sensitive = true`;
it preserves the output contract when a consumer adopts this wrapper. It does
not migrate resource addresses or state. In particular, both the wrapper and
StorageAccount already declare a distinct `time_static.time`: there is no global
move from the wrapper timestamp into `module.storage.time_static.time`.
Platform must back up and inspect its own state/address mapping before adoption.

## Private Blob access in phases

The wrapper forwards these fields to each existing `module.pe[service]`:

| Per-endpoint field | Default | Behavior |
|---|---|---|
| `manage_private_dns_zone_group` | `false` | Historical inline/Policy behavior; `true` selects the canonical AzAPI child |
| `private_dns_zone_group_name` | `"default"` | Name forwarded in both ownership modes |
| `private_dns_zone_ids` | `null` | Omit the group; with managed DNS, permits PE-first provisioning |
| `private_ip_address` | `null` | Dynamic allocation; a supplied IP uses the map key as both Storage subresource and member |

Explicit null for the ownership flag or group name uses its optional default.
For historical consumers, zone IDs still populate the PE's inline group at
creation and the canonical child's existing `ignore_changes` preserves Policy
ownership thereafter. Supplying IDs alone does not enable Terraform management.

For Terraform ownership, the PE has no inline group, retains its existing DNS
`ignore_changes`, and the canonical child creates a separate AzAPI resource.
No resource is duplicated in this wrapper. For Blob, the addresses remain:

```text
module.pe["blob"].azurerm_private_endpoint.this["this"]
module.pe["blob"].azapi_resource.private_dns_zone_group["this"]
```

The following inputs illustrate the PE-first phase (validate the IP and network
in the consumer before use; no subnet, zone or DNS record is created here):

```hcl
subnet_id = dependency.network_shared.outputs.subnet_ids["pe"]
private_endpoints = {
  blob = {
    name                          = "pep-con-prod-gwc-flowlogs-blob"
    custom_network_interface_name = "nic-con-prod-gwc-flowlogs-blob"
    private_ip_address            = "10.64.204.101"
    manage_private_dns_zone_group = true
    private_dns_zone_group_name   = "default"
    private_dns_zone_ids          = null
  }
}
# After network validation, set private_dns_zone_ids to the existing Blob zone ID.
```

With ownership enabled, null -> IDs adds only the DNS child configuration.
Removing the IDs removes that child's desired configuration: applying that
change deletes the managed group and can remove its DNS records and disrupt
clients. Disabling ownership or removing the PE entry also requires a lifecycle
review. It is not an automatic handoff to Policy. Existing DNS groups must be
imported at the child address before adoption, preserving their actual name and
zone configuration names; see [PrivateEndpoint DNS ownership and import](../PrivateEndpoint/README.md).
For a wrapper call named `storage_stack`, the import target is
`module.storage_stack.module.pe["blob"].azapi_resource.private_dns_zone_group["this"]`.

For static Blob and File IPs, `member_name` is now respectively `blob` and `file`,
matching `subresource_names`. Dynamic endpoints still omit `ip_configuration`.
Review the real plan for any existing static PE before changing its member;
AzureRM 4.80 marks `member_name` as `ForceNew`, so a different stored member can
produce a PE replacement. This correction does not promise a no-op for an
existing static configuration and performs no consumer migration.
Microsoft documents how `RequiredMembers` supplies the member name in
[Manage private endpoints](https://learn.microsoft.com/azure/private-link/manage-private-endpoint#determine-groupid-and-membername).

The account's `public_network_access_enabled` remains an independent input;
adding a PE never toggles it. Preserve the consumer's Network Watcher trusted
access/firewall profile, Defender scanner exception, `allowed_copy_scope`,
disabled Queue Analytics, Shared Key setting, account tags, roles and explicit
lock name. Their defaults and forwarding are unchanged.

### Offline verification

```console
terraform -chdir=modules/StorageAccountStack fmt -check -recursive
terraform -chdir=modules/StorageAccountStack init -backend=false
terraform -chdir=modules/StorageAccountStack validate
python scripts/test-connectivity-private-access.py --module StorageAccountStack
```

All tests use mocked providers and `command = plan`. The runner also compares
the complete managed-resource configurations across fresh mock plans: default,
explicit/null optional defaults, managed DNS absent/present/removed, static Blob
and File, and bootstrap. It checks the DNS parent/name/body and complete sensitive
Storage output without adding test-only outputs. The existing HSM/AVD and scanner
tests remain. These checks do not access Azure, migrate state or prove a real
adoption plan is a no-op; Platform must inspect its plans and test connectivity.

## Preserve existing resource-instance access

`network_rules.private_link_access` has the same shape as the leaf module and
passes through to its native AzureRM block without changing IDs or tenant:

```hcl
network_rules = {
  default_action = "Deny"
  bypass         = ["AzureServices"]
  private_link_access = [{
    endpoint_resource_id = var.existing_scanner_resource_id
    endpoint_tenant_id   = var.existing_scanner_tenant_id
  }]
}
queue_logging_enabled = false
```

The access list defaults to `[]`; each entry requires `endpoint_resource_id`,
while `endpoint_tenant_id` defaults to null (AzureRM's current tenant). The
Stack's existing `network_rules = null` default remains unchanged. Declare all
resource-instance rules to preserve; no rule or scanner is discovered or created
automatically. This configures the storage network rule, not Defender, RBAC or a
new Private Endpoint. See [StorageAccount](../StorageAccount/#resource-instance-network-access).

For an existing queue-capable account with logging enabled, import its Queue
service properties when adopting this stack revision, including on AzureRM 4.x.
For the `storage_stack` call above, the target is
`module.storage_stack.module.storage.azurerm_storage_account_queue_properties.this[0]`
and the import ID is the ARM ID of the storage account. Read `queue_logging`
for the managed settings across AzureRM majors.

The storage module documents the adoption plan, data-plane access and how to
relinquish logging while preserving CORS and metrics.
[Queue logging migration](../StorageAccount/README.md#adopting-standalone-queue-logging)

The [Identity adoption guide](../../docs/identity-module-adoption.md#storage-resource-instance-access)
describes the consumer acceptance checks. These mock tests do not replace its
real plan or verify Azure scanner access.

## Changelog — next global release

- Forward per-PE DNS ownership and group name, use the Storage service as the static IP member, and expose the sensitive leaf `resource` output. Preserve existing account defaults and resource addresses; review plans for existing static PEs.
- Forward optional `network_rules.private_link_access` to StorageAccount while preserving Queue defaults and resource addresses.
