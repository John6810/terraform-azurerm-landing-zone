# Plan-time tests for the SqlManagedInstance module.
#
# Mocks azurerm. Covers:
#   1. happy_default_naming        — convention naming + secure defaults
#   2. happy_name_override         — explicit var.name (XOR escape hatch)
#   3. happy_entra_admin           — azure_active_directory_administrator block wired
#   4. happy_with_identity         — SystemAssigned identity block wired
#   5. happy_with_lock_and_rbac    — var.lock + 1 role_assignment
#   6. validator_naming_xor_fails  — name=null + naming vars=null → failure
#   7. validator_invalid_subnet_id — non-subnet ID → failure
#   8. validator_invalid_sku       — sku not GP_/BC_ → failure
#   9. validator_vcores_too_low    — vcores 3 → failure
#  10. validator_no_admin          — no SQL creds + no entra admin → precondition failure
#  11. validator_invalid_lock_kind — lock.kind = "Bogus" → failure
#  12. validator_invalid_role_principal — principal_type = "Foo" → failure
#
# Run with:
#   cd modules/SqlManagedInstance
#   terraform init -backend=false
#   terraform test

mock_provider "azurerm" {}

# Shared required inputs. A SQL admin is supplied so the admin precondition
# is satisfied for the happy runs.
variables {
  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "frc"
  workload             = "01"
  location             = "francecentral"
  resource_group_name  = "rg-mgm-prod-frc-sqlmi"
  subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-mgm-prod-frc-network/providers/Microsoft.Network/virtualNetworks/vnet-mgm-prod-frc/subnets/snet-sqlmi"

  administrator_login          = "sqladminuser"
  administrator_login_password = "P@ssw0rd-Example-1234!"
}

# -----------------------------------------------------------------------
# Test 1: happy_default_naming — convention naming + secure defaults.
# -----------------------------------------------------------------------
run "happy_default_naming" {
  command = plan

  assert {
    condition     = azurerm_mssql_managed_instance.this.name == "sqlmi-mgm-prod-frc-01"
    error_message = "MI name must follow the sqlmi-{sub}-{env}-{region}-{workload} convention."
  }

  assert {
    condition     = azurerm_mssql_managed_instance.this.public_data_endpoint_enabled == false
    error_message = "public_data_endpoint_enabled must default to false (private-only)."
  }

  assert {
    condition     = azurerm_mssql_managed_instance.this.minimum_tls_version == "1.2"
    error_message = "minimum_tls_version must default to 1.2."
  }

  assert {
    condition     = azurerm_mssql_managed_instance.this.sku_name == "GP_Gen5" && azurerm_mssql_managed_instance.this.license_type == "LicenseIncluded"
    error_message = "Defaults must be GP_Gen5 / LicenseIncluded."
  }

  # The "sans" case: TDE-CMK is opt-in — no resource created by default, so existing
  # consumers see no plan change.
  assert {
    condition     = length(azurerm_mssql_managed_instance_transparent_data_encryption.this) == 0
    error_message = "TDE-CMK resource must NOT be created when transparent_data_encryption is null (backward compatible)."
  }
}

# -----------------------------------------------------------------------
# Test 2: happy_name_override — explicit var.name (XOR escape hatch).
# -----------------------------------------------------------------------
run "happy_name_override" {
  command = plan

  variables {
    name = "sqlmi-legacy-custom"
  }

  assert {
    condition     = azurerm_mssql_managed_instance.this.name == "sqlmi-legacy-custom"
    error_message = "MI name must match the explicit var.name override."
  }
}

# -----------------------------------------------------------------------
# Test 3: happy_entra_admin — Entra admin block wired.
# -----------------------------------------------------------------------
run "happy_entra_admin" {
  command = plan

  variables {
    entra_administrator = {
      login_username                      = "sql-admins"
      object_id                           = "00000000-0000-0000-0000-000000000009"
      principal_type                      = "Group"
      azuread_authentication_only_enabled = true
    }
  }

  assert {
    condition     = length(azurerm_mssql_managed_instance.this.azure_active_directory_administrator) == 1
    error_message = "azure_active_directory_administrator block must be emitted when entra_administrator is set."
  }

  assert {
    condition     = azurerm_mssql_managed_instance.this.azure_active_directory_administrator[0].principal_type == "Group"
    error_message = "entra_administrator.principal_type must wire through."
  }
}

# -----------------------------------------------------------------------
# Test 4: happy_with_identity — SystemAssigned identity block wired.
# -----------------------------------------------------------------------
run "happy_with_identity" {
  command = plan

  variables {
    identity = { type = "SystemAssigned" }
  }

  assert {
    condition     = azurerm_mssql_managed_instance.this.identity[0].type == "SystemAssigned"
    error_message = "identity block must wire type through."
  }
}

# -----------------------------------------------------------------------
# Test 5: happy_with_lock_and_rbac — lock + 1 role assignment.
# -----------------------------------------------------------------------
run "happy_with_lock_and_rbac" {
  command = plan

  variables {
    lock = { kind = "CanNotDelete" }
    role_assignments = {
      "reader" = {
        role_definition_id_or_name = "Reader"
        principal_id               = "00000000-0000-0000-0000-000000000001"
      }
    }
  }

  assert {
    condition     = length(module.rbac) == 1
    error_message = "One rbac module instance must be planned for 1 role assignment."
  }

  assert {
    condition     = length(module.lock.ids) == 1
    error_message = "Lock module must plan 1 lock entry when var.lock is set."
  }
}

# -----------------------------------------------------------------------
# Test: happy_tde_cmk_versionless — the "avec" case. Identity + a versionless
# Key Vault key + default auto_rotation (true) → TDE-CMK resource is planned,
# key + rotation wire through.
# -----------------------------------------------------------------------
run "happy_tde_cmk_versionless" {
  command = plan

  variables {
    identity = { type = "SystemAssigned" }
    transparent_data_encryption = {
      key_vault_key_id = "https://kv-mgm-prod-frc-01.vault.azure.net/keys/sqlmi-tde" # versionless
    }
  }

  assert {
    condition     = length(azurerm_mssql_managed_instance_transparent_data_encryption.this) == 1
    error_message = "TDE-CMK resource must be planned when transparent_data_encryption is set."
  }
  assert {
    condition     = azurerm_mssql_managed_instance_transparent_data_encryption.this[0].key_vault_key_id == "https://kv-mgm-prod-frc-01.vault.azure.net/keys/sqlmi-tde"
    error_message = "key_vault_key_id must wire through."
  }
  assert {
    condition     = azurerm_mssql_managed_instance_transparent_data_encryption.this[0].auto_rotation_enabled == true
    error_message = "auto_rotation_enabled must default to true."
  }
}

# -----------------------------------------------------------------------
# Test: happy_tde_versioned_pinned — the deliberate escape hatch. A versioned
# key is allowed ONLY when auto_rotation_enabled = false (pin on purpose).
# -----------------------------------------------------------------------
run "happy_tde_versioned_pinned" {
  command = plan

  variables {
    identity = { type = "SystemAssigned" }
    transparent_data_encryption = {
      key_vault_key_id      = "https://kv-mgm-prod-frc-01.vault.azure.net/keys/sqlmi-tde/abcdef1234567890abcdef1234567890"
      auto_rotation_enabled = false
    }
  }

  assert {
    condition     = azurerm_mssql_managed_instance_transparent_data_encryption.this[0].auto_rotation_enabled == false
    error_message = "auto_rotation_enabled = false must pin the versioned key without a validation error."
  }
}

# -----------------------------------------------------------------------
# Test: validator_tde_requires_identity — TDE-CMK without var.identity →
# precondition failure (the identity is the vault-grant target).
# -----------------------------------------------------------------------
run "validator_tde_requires_identity" {
  command = plan

  variables {
    identity = null
    transparent_data_encryption = {
      key_vault_key_id = "https://kv-mgm-prod-frc-01.vault.azure.net/keys/sqlmi-tde"
    }
  }

  expect_failures = [azurerm_mssql_managed_instance_transparent_data_encryption.this]
}

# -----------------------------------------------------------------------
# Test: validator_tde_versioned_key_blocks_rotation — auto_rotation (default
# true) with a VERSIONED key → var validation failure (rotation footgun).
# -----------------------------------------------------------------------
run "validator_tde_versioned_key_blocks_rotation" {
  command = plan

  variables {
    identity = { type = "SystemAssigned" }
    transparent_data_encryption = {
      key_vault_key_id = "https://kv-mgm-prod-frc-01.vault.azure.net/keys/sqlmi-tde/abcdef1234567890abcdef1234567890"
    }
  }

  expect_failures = [var.transparent_data_encryption]
}

# -----------------------------------------------------------------------
# Test: validator_tde_two_key_sources — both key_vault_key_id and
# managed_hsm_key_id set → var validation failure (exactly one required).
# -----------------------------------------------------------------------
run "validator_tde_two_key_sources" {
  command = plan

  variables {
    identity = { type = "SystemAssigned" }
    transparent_data_encryption = {
      key_vault_key_id      = "https://kv-mgm-prod-frc-01.vault.azure.net/keys/sqlmi-tde"
      managed_hsm_key_id    = "https://hsm-mgm-prod-frc.managedhsm.azure.net/keys/sqlmi-tde"
      auto_rotation_enabled = false
    }
  }

  expect_failures = [var.transparent_data_encryption]
}

# -----------------------------------------------------------------------
# Test 6: validator_naming_xor_fails — name=null + naming vars=null → failure.
# -----------------------------------------------------------------------
run "validator_naming_xor_fails" {
  command = plan

  variables {
    subscription_acronym = null
    environment          = null
    region_code          = null
  }

  expect_failures = [var.name]
}

# -----------------------------------------------------------------------
# Test 7: validator_invalid_subnet_id — non-subnet ID → failure.
# -----------------------------------------------------------------------
run "validator_invalid_subnet_id" {
  command = plan

  variables {
    subnet_id = "/subscriptions/x/resourceGroups/y/providers/Microsoft.Network/virtualNetworks/vnet-x"
  }

  expect_failures = [var.subnet_id]
}

# -----------------------------------------------------------------------
# Test 8: validator_invalid_sku — sku not GP_/BC_ → failure.
# -----------------------------------------------------------------------
run "validator_invalid_sku" {
  command = plan

  variables {
    sku_name = "Bogus_Gen5"
  }

  expect_failures = [var.sku_name]
}

# -----------------------------------------------------------------------
# Test 9: validator_vcores_too_low — vcores 3 → failure.
# -----------------------------------------------------------------------
run "validator_vcores_too_low" {
  command = plan

  variables {
    vcores = 3
  }

  expect_failures = [var.vcores]
}

# -----------------------------------------------------------------------
# Test 10: validator_no_admin — no SQL creds + no entra admin → precondition.
# -----------------------------------------------------------------------
run "validator_no_admin" {
  command = plan

  variables {
    administrator_login          = null
    administrator_login_password = null
    entra_administrator          = null
  }

  expect_failures = [azurerm_mssql_managed_instance.this]
}

# -----------------------------------------------------------------------
# Test 11: validator_invalid_lock_kind — "Bogus" → failure.
# -----------------------------------------------------------------------
run "validator_invalid_lock_kind" {
  command = plan

  variables {
    lock = { kind = "Bogus" }
  }

  expect_failures = [var.lock]
}

# -----------------------------------------------------------------------
# Test 12: validator_invalid_role_principal_type — "Foo" → failure.
# -----------------------------------------------------------------------
run "validator_invalid_role_principal_type" {
  command = plan

  variables {
    role_assignments = {
      "bad" = {
        role_definition_id_or_name = "Contributor"
        principal_id               = "00000000-0000-0000-0000-000000000002"
        principal_type             = "Foo"
      }
    }
  }

  expect_failures = [var.role_assignments]
}

run "legacy_proxy_default" {
  command = plan
  variables {
    proxy_override = "Default"
  }
  assert {
    condition     = azurerm_mssql_managed_instance.this.proxy_override == "Redirect"
    error_message = "The legacy Default input must map to the current Azure Redirect mode."
  }
}

run "preserve_explicit_proxy" {
  command = plan
  variables {
    proxy_override = "Proxy"
  }
  assert {
    condition     = azurerm_mssql_managed_instance.this.proxy_override == "Proxy"
    error_message = "An instance pinned to Proxy must retain its connection mode."
  }
}

run "happy_managed_hsm_tde" {
  command = plan
  variables {
    identity = { type = "SystemAssigned" }
    transparent_data_encryption = {
      managed_hsm_key_id    = "https://example-hsm.managedhsm.azure.net/keys/sqlmi-tde/00000000000000000000000000000001"
      auto_rotation_enabled = false
    }
  }
  assert {
    condition = (
      azurerm_mssql_managed_instance_transparent_data_encryption.this[0].key_vault_key_id == var.transparent_data_encryption.managed_hsm_key_id &&
      !azurerm_mssql_managed_instance_transparent_data_encryption.this[0].auto_rotation_enabled
    )
    error_message = "The pinned HSM key and rotation setting must reach the TDE protector."
  }
}

run "reject_unsupported_minimum_tls_version" {
  command = plan
  variables {
    minimum_tls_version = "1.3"
  }
  expect_failures = [var.minimum_tls_version]
}
