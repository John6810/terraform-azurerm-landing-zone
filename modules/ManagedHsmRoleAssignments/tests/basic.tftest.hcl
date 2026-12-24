mock_provider "azurerm" {
  mock_data "azurerm_key_vault_managed_hardware_security_module_role_definition" {
    defaults = { resource_manager_id = "/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/21dbd100-6940-42c2-9190-5d6cb909625b" }
  }
}
variables { managed_hsm_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.KeyVault/managedHSMs/mhsm-test" }

run "empty_map" {
  command = plan
  assert {
    condition     = length(azurerm_key_vault_managed_hardware_security_module_role_assignment.this) == 0 && length(data.azurerm_key_vault_managed_hardware_security_module_role_definition.this) == 0 && length(output.role_assignment_ids) == 0
    error_message = "An empty map must perform no local HSM RBAC operations."
  }
}

run "role_contract" {
  command = plan
  variables {
    role_assignments = {
      crypto_user = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto User" }
      custom      = { principal_id = "33333333-3333-3333-3333-333333333333", role_definition_id = "/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/21dbd100-6940-42c2-9190-5d6cb909625b", scope = "/", name = "44444444-4444-4444-4444-444444444444" }
      key         = { principal_id = "55555555-5555-5555-5555-555555555555", role_definition_id = "/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/21dbd100-6940-42c2-9190-5d6cb909625b", scope = "/keys/example" }
    }
  }
  assert {
    condition     = azurerm_key_vault_managed_hardware_security_module_role_assignment.this["crypto_user"].name == "f93e6bca-1cfc-509b-a752-5baf0509dcd0"
    error_message = "Stable key and exact HSM ID must generate the same UUIDv5 as ManagedHsm."
  }
  assert {
    condition     = azurerm_key_vault_managed_hardware_security_module_role_assignment.this["custom"].name == "44444444-4444-4444-4444-444444444444"
    error_message = "Explicit assignment UUIDs must be preserved."
  }
  assert {
    condition     = azurerm_key_vault_managed_hardware_security_module_role_assignment.this["crypto_user"].scope == "/keys" && azurerm_key_vault_managed_hardware_security_module_role_assignment.this["custom"].scope == "/" && azurerm_key_vault_managed_hardware_security_module_role_assignment.this["key"].scope == "/keys/example"
    error_message = "Default, root and key-level scopes must remain identical."
  }
  assert {
    condition     = alltrue([for r in azurerm_key_vault_managed_hardware_security_module_role_assignment.this : r.managed_hsm_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.KeyVault/managedHSMs/mhsm-test" && r.role_definition_id == "/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/21dbd100-6940-42c2-9190-5d6cb909625b"])
    error_message = "Role definitions must resolve from names or pass through explicit IDs against the same HSM."
  }
  assert {
    condition     = length(data.azurerm_key_vault_managed_hardware_security_module_role_definition.this) == 1 && data.azurerm_key_vault_managed_hardware_security_module_role_definition.this["crypto_user"].name == "21dbd100-6940-42c2-9190-5d6cb909625b"
    error_message = "Only named built-in roles require lookup, with the unchanged GUID mapping."
  }
  assert {
    condition     = toset(keys(output.role_assignment_ids)) == toset(["crypto_user", "custom", "key"])
    error_message = "Output assignment IDs must retain the input keys."
  }
}

run "missing_role" {
  command = plan
  variables {
    role_assignments = { invalid = { principal_id = "22222222-2222-2222-2222-222222222222" } }
  }
  expect_failures = [var.role_assignments]
}

run "both_role_references" {
  command = plan
  variables {
    role_assignments = { invalid = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto User", role_definition_id = "/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/21dbd100-6940-42c2-9190-5d6cb909625b" } }
  }
  expect_failures = [var.role_assignments]
}

run "unknown_role" {
  command = plan
  variables {
    role_assignments = { invalid = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Owner" } }
  }
  expect_failures = [var.role_assignments]
}

run "invalid_scope" {
  command = plan
  variables {
    role_assignments = { invalid = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_id = "/Microsoft.KeyVault/providers/Microsoft.Authorization/roleDefinitions/21dbd100-6940-42c2-9190-5d6cb909625b", scope = "/secrets" } }
  }
  expect_failures = [var.role_assignments]
}

run "invalid_hsm_id" {
  command = plan
  variables {
    managed_hsm_id = "https://mhsm-test.managedhsm.azure.net"
  }
  expect_failures = [var.managed_hsm_id]
}


run "all_builtin_role_mappings" {
  command = plan
  variables {
    role_assignments = {
      role_0 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Administrator" }
      role_1 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto Officer" }
      role_2 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto User" }
      role_3 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Policy Administrator" }
      role_4 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto Auditor" }
      role_5 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto Service Encryption User" }
      role_6 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Crypto Service Release User" }
      role_7 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Backup" }
      role_8 = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_name = "Managed HSM Restore" }
    }
  }
  assert {
    condition = alltrue([for k, definition in data.azurerm_key_vault_managed_hardware_security_module_role_definition.this : definition.name == {
      "Managed HSM Administrator"                  = "a290e904-7015-4bba-90c8-60543313cdb4"
      "Managed HSM Crypto Officer"                 = "515eb02d-2335-4d2d-92f2-b1cbdf9c3778"
      "Managed HSM Crypto User"                    = "21dbd100-6940-42c2-9190-5d6cb909625b"
      "Managed HSM Policy Administrator"           = "4bd23610-cdcf-4971-bdee-bdc562cc28e4"
      "Managed HSM Crypto Auditor"                 = "2c18b078-7c48-4d3a-af88-5a3a1b3f82b3"
      "Managed HSM Crypto Service Encryption User" = "33413926-3206-4cdd-b39a-83574fe37a17"
      "Managed HSM Crypto Service Release User"    = "21dbd100-6940-42c2-9190-5d6cb909625c"
      "Managed HSM Backup"                         = "7b127d3c-77bd-4e3e-bbe0-dbb8971fa7f8"
      "Managed HSM Restore"                        = "6efe6056-5259-49d2-8b3d-d3d73544b20b"
    }[var.role_assignments[k].role_definition_name]])
    error_message = "All nine named built-ins must keep the same GUID mapping as ManagedHsm."
  }
}
