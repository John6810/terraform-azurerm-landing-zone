# ManagedHsmRoleAssignments

Manage local RBAC assignments on an **existing, activated Managed HSM** in a
separate Terraform/Terragrunt unit. This module creates no HSM, managed identity,
Azure RBAC assignment, key or security domain. It performs no backup/restore.
The only managed resource is
`azurerm_key_vault_managed_hardware_security_module_role_assignment.this[<key>]`.

## Usage

```hcl
module "hsm_access" {
  source         = "../ManagedHsmRoleAssignments"
  managed_hsm_id = var.existing_hsm_id
  role_assignments = {
    crypto_user = {
      principal_id         = var.existing_principal_id
      role_definition_name = "Managed HSM Crypto User"
      scope                = "/keys"
    }
  }
}
```

The example illustrates the contract; migrating consumers must retain their
actual existing map keys, principals, roles and scopes.

## Inputs and outputs

- `managed_hsm_id`: required, non-null ARM ID ending in
  `/providers/Microsoft.KeyVault/managedHSMs/<name>`; not a data-plane URL.
- `role_assignments`: non-null map, default `{}`. Each object has
  `principal_id` (required), `scope` (default `/keys`), `role_definition_name`,
  `role_definition_id`, and `name` (all three default null).
- Set exactly one of `role_definition_name` or `role_definition_id`.
  Supported built-ins are identical to [`ManagedHsm`](../ManagedHsm/):
  Managed HSM Administrator, Crypto Officer, Crypto User, Policy Administrator,
  Crypto Auditor, Crypto Service Encryption User, Crypto Service Release User,
  Backup and Restore (each name has the `Managed HSM ` prefix).
- Scope must be `/`, `/keys` or `/keys/<key-name>`.
- `name` preserves an explicit UUID. Otherwise the exact existing formula is
  `uuidv5("url", "${managed_hsm_id}|${map_key}")`. Keep the ARM ID's exact casing
  and the stable map key during migration; neither is normalized.
- Output `role_assignment_ids`: map of input key to provider assignment ID.

Named roles use the same GUID mapping and role-definition data source as
ManagedHsm. Explicit IDs pass through unchanged, for example
`/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/<guid>`.
An empty map performs no role-definition reads or assignment operations.
Requires Terraform >= 1.12 and AzureRM ~> 5.0.

## Local RBAC and migration

Both **plan/refresh and apply** require access to the activated HSM's endpoint
and sufficient **LOCAL HSM RBAC**, including role-definition/assignment reads
and assignment writes for changes. Azure Owner/Contributor on the ARM HSM alone
does not provide local HSM access. Use a dedicated access pipeline with existing
authorized credentials; this module does not bootstrap or grant its own access.
See Microsoft's [Managed HSM access-control model](https://learn.microsoft.com/azure/key-vault/managed-hsm/access-control).

The existing ManagedHsm and ManagedHsmStack resource addresses remain unchanged.
For the same state, a consumer can declare a `moved` block, for example:

```hcl
moved {
  from = module.hsm.module.hsm.azurerm_key_vault_managed_hardware_security_module_role_assignment.this["crypto_user"]
  to   = module.hsm_access.azurerm_key_vault_managed_hardware_security_module_role_assignment.this["crypto_user"]
}
```

Adapt the example to actual state addresses. A move between separate Terragrunt
states (such as `90-governance/HSM-Access`) cannot be achieved with that block
alone: Platform must coordinate its state migration, preserving IDs and avoiding
a destroy in the source state or duplicate ownership in the destination. No
migration, import or state command is executed by this module change.

## Testing

Plan-only provider mocks cover deterministic/explicit assignment names, name
lookup/explicit role IDs, scopes, empty maps, and invalid role references, scope
or HSM ID. The original ManagedHsm suite checks the same fixed UUIDv5 vector and
assignment contract. Real consumer plans must confirm preservation of the
existing assignments after migration.

## Changelog — next global release

- Add standalone local HSM RBAC management compatible with ManagedHsm assignment names.
