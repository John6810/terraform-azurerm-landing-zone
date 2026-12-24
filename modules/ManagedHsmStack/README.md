# ManagedHsmStack

Batteries-included **Managed HSM + Private Endpoint** — composes the canonical [`../ManagedHsm`](../ManagedHsm/) and [`../PrivateEndpoint`](../PrivateEndpoint/) leaf modules. The **Stack** counterpart to the `ManagedHsm` leaf, mirroring [`KeyVaultStack`](../KeyVaultStack/) (which composes `KeyVault` + `PrivateEndpoint`).

Use this when you want a private-by-default Managed HSM in one module call. Use the bare `../ManagedHsm` leaf if you compose the Private Endpoint yourself.

## What it creates

- **`../ManagedHsm`** — the HSM (hardened: purge protection forced, deny-by-default ACLs, public access off, `prevent_destroy`). All HSM inputs are forwarded; the leaf owns their validation.
- **`../PrivateEndpoint`** — a single Private Endpoint targeting the HSM, sub-resource **`managedhsm`**, wired to the `privatelink.managedhsm.azure.net` DNS zone.

The Resource Group is **caller-provided** (`resource_group_name`) — repo convention. Wire it from a `../ResourceGroup` module instance upstream.

## Naming

- HSM: `mhsm-{acr}-{env}-{region}[-{workload}]` (workload optional) → `mhsm-idt-prod-gwc`.
- Private Endpoint: `pep-{hsm_name}` → `pep-mhsm-idt-prod-gwc`.

## Managed HSM vs Key Vault private link

| | sub-resource | private DNS zone |
|---|---|---|
| Key Vault | `vault` | `privatelink.vaultcore.azure.net` |
| **Managed HSM** | `managedhsm` | `privatelink.managedhsm.azure.net` |

## Usage

```hcl
module "hsm_stack" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/ManagedHsmStack?ref=v0.3.0"

  subscription_acronym = "idt"
  environment          = "prod"
  region_code          = "gwc"
  # workload           = "keys"   # optional

  location            = "germanywestcentral"
  resource_group_name = azurerm_resource_group.hsm.name

  admin_object_ids = [data.azurerm_client_config.current.object_id]

  subnet_id            = module.network.subnet_ids["snet-pe"]
  private_dns_zone_ids = [module.dns.zone_ids["privatelink.managedhsm.azure.net"]]

  lock = { kind = "CanNotDelete" }
  tags = { Environment = "Production" }
}
```

## Inputs

Naming + HSM inputs are forwarded to `../ManagedHsm` (see its README for full semantics — `purge_protection_enabled` is forced `true` there).

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `name` | `string` | `null` | Explicit HSM name (3-24). Null = derived. |
| `subscription_acronym` / `environment` / `region_code` | `string` | `null` | Naming components. |
| `workload` | `string` | `null` | **Optional** naming suffix. |
| `location` | `string` | — (required) | Azure region. |
| `resource_group_name` | `string` | — (required) | RG for HSM + PE. |
| `subnet_id` | `string` | — (required) | Subnet for the Private Endpoint. |
| `admin_object_ids` | `list(string)` | — (required) | Initial HSM admins (≥ 1). |
| `tenant_id` | `string` | `null` | Tenant ID (null = current). |
| `sku_name` | `string` | `"Standard_B1"` | HSM SKU. |
| `soft_delete_retention_days` | `number` | `90` | 7-90. |
| `public_network_access_enabled` | `bool` | `false` | Public access (default off). |
| `network_acls` | `object({ bypass, default_action })` | `{ AzureServices, Deny }` | HSM firewall. |
| `lock` | `object({ kind, name })` | `null` | Optional lock on the HSM. |
| `role_assignments` | `map(object(...))` | `{}` | Local-RBAC (data-plane) role assignments, forwarded to `../ManagedHsm` (requires HSM activation — see its README). |
| `enable_backup_identity` | `bool` | `false` | Create a user-assigned MI for HSM backup/restore (see below). |
| `manage_backup_identity_attachment` | `bool` | `false` | Attach the existing backup UAMI through ARM; requires `enable_backup_identity = true`. |
| `backup_identity_name` | `string` | `null` | Override for the backup UAMI name (null = `id-{hsm_name}-backup`). |
| `backup_storage_scope_id` | `string` | `null` | Storage account/container id to grant the UAMI `Storage Blob Data Contributor`. |
| `private_dns_zone_ids` | `list(string)` | `null` | DNS zone IDs for the PE (use `privatelink.managedhsm.azure.net`). |
| `pe_private_ip_address` | `string` | `null` | Optional static PE IP. |
| `pe_custom_network_interface_name` | `string` | `null` | Optional PE NIC name. |
| `tags` | `map(string)` | `{}` | Tags. |

## Outputs

| Name | Description |
|------|-------------|
| `resource_group_name` | RG name (passthrough). |
| `hsm_id` / `hsm_name` / `hsm_uri` | Managed HSM identifiers. |
| `hsm_lock_ids` | HSM lock IDs (empty when no lock). |
| `hsm_role_assignment_ids` | Local-RBAC role assignment IDs (empty when none). |
| `backup_identity_id` / `backup_identity_principal_id` / `backup_identity_client_id` | Backup UAMI identifiers (null when `enable_backup_identity = false`). |
| `backup_identity_attachment` | Managed attachment target IDs and returned ARM identity configuration; null when disabled. |
| `private_endpoint_id` / `private_endpoint_name` / `private_endpoint_ip` | Private Endpoint identifiers. |

## Backup identity (`enable_backup_identity`)

Managed HSM **full backup/restore** authenticates to the backup storage account via a **user-assigned managed identity** holding `Storage Blob Data Contributor` on the container ([backup/restore](https://learn.microsoft.com/azure/key-vault/managed-hsm/backup-restore)). Set `enable_backup_identity = true` and the Stack composes `../ManagedIdentity` to create that UAMI; pass `backup_storage_scope_id` to also grant the storage role.

```hcl
enable_backup_identity  = true
backup_storage_scope_id = azurerm_storage_container.mhsm_backup.resource_manager_id
```

### Optional ARM attachment

```hcl
enable_backup_identity            = true
manage_backup_identity_attachment = true
```

`manage_backup_identity_attachment` is a non-nullable bool, default `false`.
Explicit null also selects false. True requires `enable_backup_identity = true`.
The existing `module.backup_identity[0].id` is attached to `module.hsm.id` using
`azapi_update_resource.backup_identity_attachment[0]`, targeting stable
[`Microsoft.KeyVault/managedHSMs@2024-11-01`](https://learn.microsoft.com/azure/templates/microsoft.keyvault/2024-11-01/managedhsms).
AzureRM 4.81.0 has no native identity block; the extension requires AzAPI `~> 2.10`.
When disabled it adds neither an ARM read nor a write tracker. The existing
out-of-band attachment workflow remains possible.

This is **additive attachment management**, not ownership of the full identity
set. AzAPI reads the HSM and recursively merges `userAssignedIdentities`; other
UAMI keys remain in the resulting ARM request. An opt-in ARM data read preserves
a system-assigned identity by selecting `SystemAssigned,UserAssigned` when
necessary. Unexpected identity types fail closed. Do not use another writer to
manage the same identity set concurrently; ARM read/merge/write is not atomic.
Removing this tracker or disabling the option neither detaches the identity nor
deletes/purges the HSM. Identity removal requires a separately reviewed change.

#### ARM ID casing and JSON dictionary keys

The ARM GET can return an attached UAMI key containing `resourcegroups` while
AzureRM provides the same ID with `resourceGroups`. ARM identifies the same
resource, but AzAPI's JSON map merge treats those strings as different keys.
Using the AzureRM spelling unconditionally can therefore add a duplicate UAMI
key to the PUT and cause HTTP 400 `InvalidRequestContent`, even for an existing
association.

The opt-in read exports the existing `identity.userAssignedIdentities` keys.
The module compares each whole ID with `lower(existing_id) == lower(backup_id)`:

- One match: reuse that GET key exactly, preserving all of its original casing.
- No match: use `module.backup_identity[0].id` unchanged.
- Multiple matches: fail the update precondition rather than choose an ambiguous key.

Only the selected backup key is present in the configured body. Other UAMIs
remain untouched by the recursive merge, and SystemAssigned handling is retained.
The module does not lowercase the whole dictionary, detach an identity, or use
`ignore_casing` as a substitute for constructing the correct request key. The
existing `backup_identity_attachment.identity_id` output still uses the module's
ID; the returned `identity` object shows ARM's key spelling. Avoid concurrent
identity changes between discovery and update and replan when the set changes.

See [ARM casing guidance](https://learn.microsoft.com/azure/azure-resource-manager/management/resource-name-rules)
and the [AzAPI dictionary merge implementation](https://github.com/Azure/terraform-provider-azapi/blob/v2.13.0/utils/json.go).

The `backup_identity_attachment` output is null when disabled; otherwise it
contains `hsm_id`, `identity_id`, and the ARM response's `identity` configuration
for acceptance checks. An existing association can be taken under this tracker
without recreating the HSM or UAMI. Its first creation may repeat an ARM update;
mocks do not prove a no-op against an existing subscription. Inspect the consumer
plan and the returned identity configuration.

The deployment principal needs ARM HSM read/write and permission to assign the
UAMI (the `Microsoft.ManagedIdentity/userAssignedIdentities/assign/action`
action, such as Managed Identity Operator scoped to that UAMI). No local HSM
cryptographic privileges are needed for this ARM extension. No permissions are
granted by enabling attachment; existing `backup_storage_scope_id` behavior is
unchanged. Attachment does not activate the HSM, download its security domain,
create keys or start backup/restore. Backup execution remains a separate workflow
after activation and access checks; see Microsoft's [backup/restore guide](https://learn.microsoft.com/azure/key-vault/managed-hsm/backup-restore).

## Out of scope

Same as the `../ManagedHsm` leaf: **security-domain activation** (3-10 KV certs + quorum), keys and backup/restore execution, and the provider `purge_soft_deleted_hardware_security_modules_on_destroy` toggle. The private DNS **zone** itself is caller-provided (pass its id via `private_dns_zone_ids`).

## Testing

`tests/basic.tftest.hcl` — plan-time, `mock_provider "azurerm"`: HSM+PE composition, name wiring (HSM + PE, incl. optional workload), `managedhsm` sub-resource, and Stack-specific validators (subnet id, PE IP). Run: `terraform init -backend=false && terraform test`.

`tests/backup_identity_attachment.tftest.hcl` adds plan-only AzureRM/AzAPI mocks
for opt-out/null defaults, the UAMI guardrail, exact ARM body/IDs, system identity
preservation and unexpected identity rejection. Casing regression tests inspect
the planned request key and model a case-sensitive dictionary-key merge: the
`resourceGroups`/`resourcegroups` case produces no duplicate and preserves a
second UAMI. They also cover an absent identity, other casing differences and
ambiguous matches. These checks do not execute an Azure PUT or replace Platform's
real plan and acceptance checks. For separate local HSM RBAC use
[`ManagedHsmRoleAssignments`](../ManagedHsmRoleAssignments/), leaving the Stack's
existing assignment addresses unchanged for other consumers. See the
[Identity adoption guide](../../docs/identity-module-adoption.md).

## Changelog — next global release

- Add opt-in, additive ARM attachment of the existing backup identity and an acceptance output.
- Reuse the exact existing UAMI dictionary key across ARM ID casing differences; reject ambiguous matches before updating.
