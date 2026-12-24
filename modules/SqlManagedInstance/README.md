# SqlManagedInstance

Creates an **Azure SQL Managed Instance** (`Microsoft.Sql/managedInstances`), secure-by-default (private-only data endpoint, TLS 1.2), with optional Entra admin, managed identity, lock and RBAC.

## Network prerequisite (not created by this module)

SQL MI can **only** be deployed into a **dedicated subnet** that is:

- **delegated** to `Microsoft.Sql/managedInstances`,
- associated with a **network security group** and a **route table** (service-aided configuration),
- sized for at least **32 IP addresses** (`/27` minimum; larger recommended).

The caller provides this subnet via `subnet_id`. See [SQL MI connectivity architecture](https://learn.microsoft.com/azure/azure-sql/managed-instance/connectivity-architecture-overview#network-requirements).

## Usage

```hcl
module "sql_managed_instance" {
  source = "../SqlManagedInstance"

  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "frc"
  workload             = "01"
  location             = "francecentral"
  resource_group_name  = "rg-mgm-prod-frc-sqlmi"

  subnet_id = dependency.subnet.outputs.id # dedicated, delegated subnet

  sku_name           = "GP_Gen5"
  vcores             = 4
  storage_size_in_gb = 32
  license_type       = "LicenseIncluded"

  # Entra-only admin (no SQL password); or set administrator_login + _password.
  entra_administrator = {
    login_username                      = "sql-admins"
    object_id                           = "00000000-0000-0000-0000-000000000000"
    principal_type                      = "Group"
    azuread_authentication_only_enabled = true
  }

  tags = { Environment = "Production" }
}
```

## Notes

- **At least one administrator is required** — SQL admin (`administrator_login` + `administrator_login_password`) and/or `entra_administrator`. Enforced by a precondition.
- **`prevent_destroy = true`** — the MI holds data and takes hours to (re)provision. Removing it requires editing the module.
- **Backups**: `storage_account_type` defaults to `GRS` (geo-redundant). `zone_redundant_enabled` is opt-in (tier/region dependent, adds cost).
- **CMK / TDE with your own key**: set `var.identity`, grant that identity on the Key Vault, and pass `var.transparent_data_encryption` — see [TDE with a customer-managed key](#tde-with-a-customer-managed-key-byok).

## TDE with a customer-managed key (BYOK)

By default the instance uses a **service-managed** TDE key. Set `var.transparent_data_encryption`
to switch its encryption protector (`.../encryptionProtector/current`) to **your** Key Vault or
Managed HSM key — required to satisfy the ALZ guardrail **`Enforce-Encrypt-CMK0`
(deny-sql-managed-cmk)**, which flags **both** the instance and its `encryptionProtector`. Leaving
the input `null` creates nothing (no plan change for existing consumers).

```hcl
identity = { type = "SystemAssigned" }

transparent_data_encryption = {
  key_vault_key_id      = dependency.cmk.outputs.versionless_key_id # ".../keys/<name>" — NO version
  auto_rotation_enabled = true
}
```

**Prerequisite — identity + vault grant (the module does *not* grant it for you).** The instance
identity (`var.identity`) must have **Get + WrapKey + UnwrapKey** on the vault (access-policy
model) or the **Key Vault Crypto Service Encryption User** role (RBAC model) **before** this
applies. `var.role_assignments` here is scoped to the **instance**, not the vault, so wire the
vault grant from the caller (e.g. the `RoleAssignment`/`KeyVault` module at the vault scope) using
this module's `identity_principal_id` output. If the grant is missing or later revoked, the
databases go **Inaccessible**.

**Use a versionless key ID.** TDE auto-rotation always tracks the key's *latest* version, so a
**versioned** key ID pins encryption and **blocks rotation** — the exact trap that costs our AKS
etcd-KMS key a 30-day rotation policy exemption. The module enforces this: `auto_rotation_enabled =
true` (the default) with a versioned `key_vault_key_id` fails at plan. To pin a version
deliberately, set `auto_rotation_enabled = false`.

> A `null` grant/key or a firewalled vault surfaces later as the databases going *Inaccessible*,
> not as a create error — verify the grant and the MI→vault network path (the MI subnet NSG must
> allow the vault endpoint) before relying on it.

## Migrating to AzureRM 5

AzureRM 5 accepts `minimum_tls_version = "1.2"`. Before adopting this version
on an existing deployment, confirm application clients can connect with TLS
1.2 or later and set the minimum to 1.2.

The module accepts either `transparent_data_encryption.key_vault_key_id` or
`managed_hsm_key_id` and passes the selected URL to the provider's common
`key_vault_key_id` field. Preserve the existing key URI, rotation setting,
identity and grants. Check the refreshed plan for the same TDE protector.

AzureRM 5 defaults to `Redirect`. Azure now interprets the legacy `Default`
value as `Redirect` and converted older instances using `Default` to `Proxy`.
Read the effective connection mode on an existing instance before upgrading.
Set `proxy_override = "Proxy"` explicitly when retaining that mode.
[SQL Managed Instance connection types](https://learn.microsoft.com/en-us/azure/azure-sql/managed-instance/connection-types-overview)

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| name | Optional explicit name. If null, computed (sqlmi-{sub}-{env}-{region}-{workload}). | `string` | `null` | No |
| subscription_acronym / environment / region_code / workload | Naming components. | `string` | see vars | Conditional |
| location | Azure region. | `string` | -- | Yes |
| resource_group_name | Resource group name. | `string` | -- | Yes |
| subnet_id | Dedicated subnet delegated to Microsoft.Sql/managedInstances. | `string` | -- | Yes |
| administrator_login | SQL admin login. | `string` | `null` | Conditional |
| administrator_login_password | SQL admin password (**sensitive**). | `string` | `null` | Conditional |
| entra_administrator | Entra (Azure AD) admin object. | `object` | `null` | Conditional |
| sku_name | SKU (GP_*/BC_*). | `string` | `"GP_Gen5"` | No |
| vcores | vCores (>=4). | `number` | `4` | No |
| storage_size_in_gb | Storage GB (32-16384). | `number` | `32` | No |
| license_type | LicenseIncluded / BasePrice. | `string` | `"LicenseIncluded"` | No |
| storage_account_type | Backup redundancy (LRS/ZRS/GRS/GZRS). | `string` | `"GRS"` | No |
| public_data_endpoint_enabled | Public data endpoint. | `bool` | `false` | No |
| minimum_tls_version | Minimum TLS version. AzureRM 5 accepts `1.2`. | `string` | `"1.2"` | No |
| proxy_override | Default/Proxy/Redirect. | `string` | `null` | No |
| zone_redundant_enabled | Zone redundancy (opt-in). | `bool` | `false` | No |
| collation / timezone_id / maintenance_configuration_name / dns_zone_partner_id | Optional MI settings. | `string` | `null` | No |
| identity | Managed identity object (prerequisite for TDE-CMK). | `object` | `null` | No |
| transparent_data_encryption | Optional TDE with a customer-managed key: `{ key_vault_key_id?, managed_hsm_key_id?, auto_rotation_enabled? }`. Null = service-managed key (no change). Requires `identity` + a vault grant; prefer a versionless key. See [TDE section](#tde-with-a-customer-managed-key-byok). | `object` | `null` | No |
| lock | Optional resource lock. | `object` | `null` | No |
| role_assignments | RBAC map (delegated to ../RoleAssignment). | `map(object)` | `{}` | No |
| tags | Tags. | `map(string)` | `{}` | No |

## Outputs

| Name | Description |
|------|-------------|
| id | The ID of the Managed Instance |
| name | The name of the Managed Instance |
| fqdn | Fully qualified domain name |
| dns_zone | DNS zone (partner/failover-group setups) |
| identity_principal_id | Managed identity principal ID (null if none) |
| identity_tenant_id | Managed identity tenant ID (null if none) |
| resource | Complete resource object (**sensitive**) |
| lock_id | Management lock ID (null if no lock) |
| role_assignment_ids | Map of role assignment key => ID |
| tde_id | ID of the customer-managed-key TDE resource (null if not enabled) |
