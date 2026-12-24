# StorageAccount

Creates an Azure Storage Account with configurable replication, network access, identity, blob/container retention, optional containers, management lock, and RBAC role assignments. Names follow `st{subscription_acronym}{environment}{region_code}{workload}` (lowercase alphanumeric only).

## Resource-instance network access

`network_rules.private_link_access` is an optional list, default `[]`. Entries
contain a required `endpoint_resource_id` and an optional `endpoint_tenant_id`.
When the tenant is omitted/null, AzureRM uses its current tenant. Values are
passed unchanged to the native `network_rules.private_link_access` block.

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

Declare all existing resource-instance rules that must be retained. The empty
default adds no rules and does not discover existing rules automatically.
`network_rules = null` still omits the entire firewall block. Other firewall,
public-access, resource-address and authentication defaults are unchanged.

Despite the provider block name, this configures an existing storage account's
[resource-instance network rules](https://learn.microsoft.com/azure/storage/common/storage-network-security-resource-instances),
not Private Endpoint or scanner resources. It does not configure Defender or
grant data-plane RBAC. For adoption, pass the already observed resource and
tenant IDs and verify the consumer plan retains the existing rule.

## Adopting standalone Queue logging

AzureRM 5 removes inline `queue_properties`. This revision uses
`azurerm_storage_account_queue_properties.this[0]` on supported 4.x and 5.x
providers. Standard `Storage` and `StorageV2` accounts enable read, write and
delete logging with ten days of retention by default. Other account profiles
and a fresh `queue_logging_enabled = false` configuration omit the resource.

**Existing queue-capable account with logging enabled.** Import its Queue
service properties on the first plan using this revision, even on AzureRM 4.x.
The import ID is the ARM ID of the storage account. For a root calling this
module as `storage_account`, replace the example ID with the actual account ID.

```hcl
import {
  to = module.storage_account.azurerm_storage_account_queue_properties.this[0]
  id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.Storage/storageAccounts/stexample"
}
```

Review a normally refreshed plan. Expect an import at that address and the
existing account at its original address. Check logging flags and retention,
and verify existing CORS rules and hourly/minute metrics are preserved. A
planned creation on an existing account can reset those service settings.
Fresh accounts can create the properties resource normally. If a separate
Terraform resource already owns the singleton, keep a single owner.

**Relinquishing management after import or creation.** AzureRM resets the
whole Queue service configuration when it deletes this resource. The module
uses `prevent_destroy` to catch a switch to `queue_logging_enabled = false`
while the address is tracked. To preserve remote settings, set the input to
false and detach only the dedicated Queue properties address from state in
the deployment workspace before applying. Review the next plan for zero Queue
deletions and zero account replacements. Removing the entire module also
removes its lifecycle guard.

The runner must reach the Queue endpoint. When shared keys are disabled,
configure the root AzureRM provider with `storage_use_azuread = true` and
grant its identity permission to read and update Queue service properties.
[Azure Storage authorization](https://learn.microsoft.com/en-us/rest/api/storageservices/authorize-with-azure-active-directory#permissions-for-queue-service-operations)

Callers can read `queue_logging` across both provider majors. The sensitive
`resource` output follows the provider schema. AzureRM 5 removes
`queue_properties` and `static_website` from that object.
[AzureRM Queue properties and import](https://registry.terraform.io/providers/hashicorp/azurerm/5.16.0/docs/resources/storage_account_queue_properties)

## Usage

### Standalone

```hcl
module "storage_account" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/StorageAccount?ref=v0.2.30"

  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "diag"
  location             = "germanywestcentral"
  resource_group_name  = "rg-mgm-prod-gwc-storage"

  account_replication_type      = "ZRS"
  public_network_access_enabled = false

  role_assignments = {
    blob_contributor = {
      role_definition_id_or_name = "Storage Blob Data Contributor"
      principal_id               = "00000000-0000-0000-0000-000000000000"
    }
  }

  lock = { kind = "CanNotDelete" }
  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/StorageAccount"
}

inputs = {
  subscription_acronym          = include.sub.locals.subscription_acronym
  environment                   = include.root.inputs.environment
  region_code                   = include.root.inputs.region_code
  workload                      = "diag"
  location                      = include.root.inputs.location
  resource_group_name           = dependency.rg.outputs.name
  public_network_access_enabled = false
  tags                          = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | `>= 4.9, < 6.0` |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| name | Explicit name (3-24 lowercase alphanumeric). If null, computed. | `string` | `null` | No |
| subscription_acronym | Subscription acronym (e.g. mgm, api) | `string` | `null` | No |
| environment | Environment (e.g. prod, nprd) | `string` | `null` | No |
| region_code | Region code (e.g. gwc, weu) | `string` | `null` | No |
| workload | Workload suffix. Lowercase alphanumeric only. | `string` | `null` | No |
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Resource group name | `string` | -- | Yes |
| account_tier | Standard or Premium | `string` | `"Standard"` | No |
| account_replication_type | LRS, GRS, RAGRS, ZRS, GZRS, RAGZRS | `string` | `"ZRS"` | No |
| account_kind | StorageV2, BlobStorage, BlockBlobStorage, FileStorage | `string` | `"StorageV2"` | No |
| public_network_access_enabled | Enable public network access | `bool` | `false` | No |
| shared_access_key_enabled | Enable shared access keys | `bool` | `false` | No |
| default_to_oauth_authentication | Default to AAD/OAuth auth in portal/CLI. CAF recommendation — nudges admins away from shared-key auth. | `bool` | `true` | No |
| cross_tenant_replication_enabled | Block cross-tenant object replication. Default false — keeps data inside the tenant. | `bool` | `false` | No |
| infrastructure_encryption_enabled | **BREAKING (v0.2.30)** — second platform-managed encryption layer (CAF defense-in-depth). Immutable post-creation. Pin `false` before upgrading if existing SA used the old default. | `bool` | `true` | No |
| local_user_enabled | Enable local users for SFTP/NFS. Default false (CAF) — set true when SFTP/NFS is explicitly required. | `bool` | `false` | No |
| customer_managed_key | CMK config: `{ key_vault_key_id, user_assigned_identity_id }`. Requires identity_type to include UserAssigned. | `object({...})` | `null` | No |
| identity_type | SystemAssigned, UserAssigned, or both | `string` | `null` | No |
| identity_ids | Set of UAMI resource IDs. CMK UAMI is auto-merged — no need to repeat it here. | `set(string)` | `[]` | No |
| blob_delete_retention_days | Retention days for deleted blobs (1-365) | `number` | `30` | No |
| container_delete_retention_days | Retention days for deleted containers (1-365) | `number` | `30` | No |
| blob_versioning_enabled | Enable blob versioning for soft-delete and ransomware protection. | `bool` | `false` | No |
| blob_change_feed_enabled | Enable blob change feed (audit log of all blob changes). | `bool` | `false` | No |
| blob_last_access_time_enabled | Track last access time on blobs for lifecycle management policies. | `bool` | `false` | No |
| containers | Map of containers to create. Key is arbitrary. | `map(object({...}))` | `{}` | No |
| file_shares | Map of file shares. Each entry: `{ name, quota_gb, access_tier (optional) }`. | `map(object({...}))` | `{}` | No |
| azure_files_authentication | AD/AAD-DS/Entra Kerberos auth for SMB. `active_directory` sub-object required when `directory_type = "AD"`. | `object({...})` | `null` | No |
| network_rules | Network ACLs. `{ default_action, bypass, virtual_network_subnet_ids, ip_rules }`. | `object({...})` | `null` | No |
| sas_policy | SAS token expiration policy. `{ expiration_period (ISO 8601 d.HH:mm:ss), expiration_action ("Log"\|"Block") }`. | `object({...})` | `null` | No |
| role_assignments | Map of role assignments on the Storage Account. Key is arbitrary. | `map(object({...}))` | `{}` | No |
| lock | Management lock (CanNotDelete or ReadOnly) | `object({ kind = string, name = optional(string) })` | `null` | No |
| tags | Tags | `map(string)` | `{}` | No |

## Outputs

| Name | Description |
|------|-------------|
| id | Storage Account ID |
| name | Storage Account name |
| primary_blob_endpoint | Primary blob endpoint URL |
| primary_file_endpoint | Primary Azure Files endpoint URL |
| queue_logging | Managed Queue Analytics logging settings, or null when this module does not manage them |
| primary_access_key | Primary access key (`sensitive = true`) |
| file_shares | Map of file share key => `{ id, name, url }` |
| containers | Map of container key => `{ id, name }` |

## Breaking changes (v0.2.30)

### `infrastructure_encryption_enabled` default flipped to `true`

CAF defense-in-depth guidance recommends infrastructure encryption (a second platform-managed encryption layer) for sensitive workloads. v0.2.30 flips the default from `false` to `true` to align with CAF.

**Impact for callers**: If your existing deployment relied on the legacy default (`infrastructure_encryption_enabled = false`), upgrading will trigger Storage Account destroy+recreate on next apply — **`infrastructure_encryption_enabled` is immutable post-creation per Azure**.

**Migration recipe**:

1. **Before upgrading**: pin the legacy value explicitly in your caller config:
   ```hcl
   module "storage" {
     source                            = "..."
     infrastructure_encryption_enabled = false   # pin legacy default
     # other args...
   }
   ```
2. Upgrade to v0.2.30. The pin overrides the new default — no destroy/recreate.
3. **For NEW deployments**: omit the variable to get the secure default `true`.

### Other default flips (non-breaking)

- `default_to_oauth_authentication` default `false → true` (CAF — nudges portal/CLI to AAD auth; Terraform behavior unchanged).
- `local_user_enabled` default `true → false` (CAF — set `true` explicitly if SFTP/NFS is needed).

## Changelog — next global release

- Add optional resource-instance network rules through `network_rules.private_link_access`.
