# ARM attachment only; no live HSM/data-plane calls are made by these tests.
mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}
variables {
  name                = "mhsm-test"
  location            = "germanywestcentral"
  resource_group_name = "test"
  tenant_id           = "00000000-0000-0000-0000-000000000000"
  admin_object_ids    = ["11111111-1111-1111-1111-111111111111"]
  subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Network/virtualNetworks/test/subnets/test"
}
override_resource {
  target          = module.hsm.azurerm_key_vault_managed_hardware_security_module.this
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.KeyVault/managedHSMs/mhsm-test" }
}
override_resource {
  target          = module.backup_identity[0].azurerm_user_assigned_identity.this
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup" }
}
override_data {
  target = data.azapi_resource.backup_identity_target[0]
  values = { output = { identity_type = "UserAssigned", user_assigned_identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"] } }
}
override_resource {
  target          = azapi_update_resource.backup_identity_attachment[0]
  override_during = plan
  values          = { output = { identity = { type = "UserAssigned", userAssignedIdentities = { "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup" = {} } } } }
}

run "default_unchanged" {
  command = plan
  assert {
    condition     = length(data.azapi_resource.backup_identity_target) == 0 && length(azapi_update_resource.backup_identity_attachment) == 0 && output.backup_identity_attachment == null
    error_message = "Defaults must add neither ARM read nor update tracker."
  }
}

run "identity_without_attachment" {
  command = plan
  variables {
    enable_backup_identity = true
  }
  assert {
    condition     = length(data.azapi_resource.backup_identity_target) == 0 && length(azapi_update_resource.backup_identity_attachment) == 0 && output.backup_identity_attachment == null
    error_message = "Creating a backup UAMI alone must retain the existing opt-out behavior."
  }
  assert {
    condition     = length(module.backup_identity) == 1
    error_message = "The existing backup UAMI remains available."
  }
}

run "null_attachment_is_disabled" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = null
  }
  assert {
    condition     = length(data.azapi_resource.backup_identity_target) == 0 && length(azapi_update_resource.backup_identity_attachment) == 0 && output.backup_identity_attachment == null
    error_message = "Explicit null must use the non-nullable false default."
  }
}

run "reject_attachment_without_identity" {
  command = plan
  variables {
    manage_backup_identity_attachment = true
  }
  expect_failures = [var.manage_backup_identity_attachment]
}

run "attach_existing_identity" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  assert {
    condition     = azapi_update_resource.backup_identity_attachment[0].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.KeyVault/managedHSMs/mhsm-test" && data.azapi_resource.backup_identity_target[0].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.KeyVault/managedHSMs/mhsm-test"
    error_message = "Both ARM operations must target the existing HSM ID."
  }
  assert {
    condition     = jsonencode(azapi_update_resource.backup_identity_attachment[0].body) == jsonencode({ identity = { type = "UserAssigned", userAssignedIdentities = { "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup" = {} } } })
    error_message = "The managed body must contain only the existing backup identity attachment; no HSM properties, keys or security domain."
  }
  assert {
    condition     = length(module.backup_identity) == 1 && length(output.hsm_role_assignment_ids) == 0
    error_message = "Attachment must reuse the existing UAMI without adding local RBAC."
  }
  assert {
    condition     = output.backup_identity_attachment.hsm_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.KeyVault/managedHSMs/mhsm-test" && output.backup_identity_attachment.identity_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"
    error_message = "Acceptance output must identify the associated HSM and UAMI."
  }
  assert {
    condition     = azapi_update_resource.backup_identity_attachment[0].type == "Microsoft.KeyVault/managedHSMs@2024-11-01"
    error_message = "Attachment must use the verified stable ARM API."
  }
}

run "system_identity_preserved" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = { output = { identity_type = "SystemAssigned", user_assigned_identity_ids = [] } }
  }
  assert {
    condition     = azapi_update_resource.backup_identity_attachment[0].body.identity.type == "SystemAssigned,UserAssigned"
    error_message = "Existing system identity must be preserved when adding the UAMI."
  }
}

run "combined_identity_preserved" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = { output = { identity_type = "SystemAssigned, UserAssigned", user_assigned_identity_ids = [] } }
  }
  assert {
    condition     = azapi_update_resource.backup_identity_attachment[0].body.identity.type == "SystemAssigned,UserAssigned"
    error_message = "Existing system identity must be preserved when adding the UAMI."
  }
}

run "no_existing_identity" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = { output = { identity_type = null, user_assigned_identity_ids = [] } }
  }
  assert {
    condition     = azapi_update_resource.backup_identity_attachment[0].body.identity.type == "UserAssigned"
    error_message = "Existing system identity must be preserved when adding the UAMI."
  }
  assert {
    condition     = keys(azapi_update_resource.backup_identity_attachment[0].body.identity.userAssignedIdentities) == ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"]
    error_message = "When no identity exists, the body must use the module's original backup UAMI ID."
  }
}

run "unknown_identity_type_fails_closed" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = { output = { identity_type = "Unexpected", user_assigned_identity_ids = [] } }
  }
  expect_failures = [azapi_update_resource.backup_identity_attachment[0]]
}

# Model the case-sensitive dictionary-key merge with the actual planned body.
# These are not HTTP tests of AzAPI/Azure; the merge contract is source-verified.
run "reuse_get_key_case_and_preserve_other_uami" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = {
      output = {
        identity_type              = "SystemAssigned,UserAssigned"
        user_assigned_identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/OtherIdentity", "/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"]
      }
    }
  }
  assert {
    condition     = keys(azapi_update_resource.backup_identity_attachment[0].body.identity.userAssignedIdentities) == ["/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"]
    error_message = "The request must reuse the exact resourcegroups key returned by GET, preserving the casing of every other segment."
  }
  assert {
    condition     = azapi_update_resource.backup_identity_attachment[0].body.identity.type == "SystemAssigned,UserAssigned"
    error_message = "Resolving UAMI key casing must keep the existing system-assigned identity."
  }
  assert {
    condition     = toset(keys(merge({ for id in data.azapi_resource.backup_identity_target[0].output.user_assigned_identity_ids : id => {} }, azapi_update_resource.backup_identity_attachment[0].body.identity.userAssignedIdentities))) == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup", "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/OtherIdentity"])
    error_message = "Merging the planned identity dictionary must keep the second UAMI and produce no case-variant duplicate of the backup UAMI."
  }
}

run "missing_backup_keeps_module_id_and_other_uami" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = {
      output = {
        identity_type              = "UserAssigned"
        user_assigned_identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/OtherIdentity"]
      }
    }
  }
  assert {
    condition     = keys(azapi_update_resource.backup_identity_attachment[0].body.identity.userAssignedIdentities) == ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"]
    error_message = "When the backup UAMI is absent, use its module ID without changing the other identity key."
  }
  assert {
    condition     = toset(keys(merge({ for id in data.azapi_resource.backup_identity_target[0].output.user_assigned_identity_ids : id => {} }, azapi_update_resource.backup_identity_attachment[0].body.identity.userAssignedIdentities))) == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup", "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/OtherIdentity"])
    error_message = "The case-sensitive merge must contain the original other UAMI plus the newly requested backup identity."
  }
}

run "reuse_case_differences_in_all_id_segments" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = {
      output = {
        identity_type              = "UserAssigned"
        user_assigned_identity_ids = ["/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000000/RESOURCEGROUPS/TEST/PROVIDERS/MICROSOFT.MANAGEDIDENTITY/USERASSIGNEDIDENTITIES/BACKUP"]
      }
    }
  }
  assert {
    condition     = keys(azapi_update_resource.backup_identity_attachment[0].body.identity.userAssignedIdentities) == ["/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000000/RESOURCEGROUPS/TEST/PROVIDERS/MICROSOFT.MANAGEDIDENTITY/USERASSIGNEDIDENTITIES/BACKUP"]
    error_message = "Match the whole ARM ID case-insensitively and preserve the complete returned key, not just resourceGroups."
  }
}

run "ambiguous_get_keys_rejected" {
  command = plan
  variables {
    enable_backup_identity            = true
    manage_backup_identity_attachment = true
  }
  override_data {
    target = data.azapi_resource.backup_identity_target[0]
    values = {
      output = {
        identity_type              = "UserAssigned"
        user_assigned_identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup", "/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/backup"]
      }
    }
  }
  expect_failures = [azapi_update_resource.backup_identity_attachment[0]]
}
