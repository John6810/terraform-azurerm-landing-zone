# Keep this mapping and UUIDv5 seed compatible with ../ManagedHsm.
# No HSM, keys, activation or Azure RBAC resources belong in this module.
locals {
  mhsm_builtin_role_ids = {
    "Managed HSM Administrator"                  = "a290e904-7015-4bba-90c8-60543313cdb4"
    "Managed HSM Crypto Officer"                 = "515eb02d-2335-4d2d-92f2-b1cbdf9c3778"
    "Managed HSM Crypto User"                    = "21dbd100-6940-42c2-9190-5d6cb909625b"
    "Managed HSM Policy Administrator"           = "4bd23610-cdcf-4971-bdee-bdc562cc28e4"
    "Managed HSM Crypto Auditor"                 = "2c18b078-7c48-4d3a-af88-5a3a1b3f82b3"
    "Managed HSM Crypto Service Encryption User" = "33413926-3206-4cdd-b39a-83574fe37a17"
    "Managed HSM Crypto Service Release User"    = "21dbd100-6940-42c2-9190-5d6cb909625c"
    "Managed HSM Backup"                         = "7b127d3c-77bd-4e3e-bbe0-dbb8971fa7f8"
    "Managed HSM Restore"                        = "6efe6056-5259-49d2-8b3d-d3d73544b20b"
  }
}

data "azurerm_key_vault_managed_hardware_security_module_role_definition" "this" {
  for_each = { for k, v in var.role_assignments : k => v if v.role_definition_name != null }

  managed_hsm_id = var.managed_hsm_id
  name           = local.mhsm_builtin_role_ids[each.value.role_definition_name]
}

resource "azurerm_key_vault_managed_hardware_security_module_role_assignment" "this" {
  for_each = var.role_assignments

  managed_hsm_id = var.managed_hsm_id
  name           = coalesce(each.value.name, uuidv5("url", "${var.managed_hsm_id}|${each.key}"))
  scope          = each.value.scope
  principal_id   = each.value.principal_id
  role_definition_id = coalesce(
    each.value.role_definition_id,
    try(data.azurerm_key_vault_managed_hardware_security_module_role_definition.this[each.key].resource_manager_id, null),
  )
}
