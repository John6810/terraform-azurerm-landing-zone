# Contract assertions use the actual local passed to the pinned AVM.
mock_provider "alz" {}
mock_provider "azapi" {
  source = "./tests/mocks"
}
mock_provider "azurerm" {}

variables {
  management_root_id                   = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).management_root_id
  location                             = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).location
  management_subscription_id           = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).management_subscription_id
  connectivity_subscription_id         = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).connectivity_subscription_id
  subscription_placement               = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).subscription_placement
  ddos_protection_plan_id              = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).ddos_protection_plan_id
  ama_identity_id                      = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).ama_identity_id
  action_group_ids                     = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).action_group_ids
  log_analytics_workspace_id           = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).log_analytics_workspace_id
  dcr_vm_insights_id                   = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).dcr_vm_insights_id
  dcr_change_tracking_id               = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).dcr_change_tracking_id
  dcr_defender_sql_id                  = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).dcr_defender_sql_id
  private_dns_zone_resource_group_name = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).private_dns_zone_resource_group_name
  email_security_contact               = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).email_security_contact
  amba_resource_group_name             = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).amba_resource_group_name
  amba_resource_group_tags             = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).amba_resource_group_tags
  vmss_policy_not_scopes               = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).vmss_policy_not_scopes
  backup_exclusion_tags                = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).backup_exclusion_tags
  defender_plans                       = jsondecode(file("tests/fixtures/platform-key-vault-inputs.json")).defender_plans
}

run "platform_warning_omitted" {
  command = plan
  assert {
    condition     = jsonencode(local.policy_assignments_to_modify) == jsonencode(jsondecode(file("tests/fixtures/policy-assignments-baseline.json")))
    error_message = "Omitted/null must preserve the complete pre-change assignment contract, with no new mg-plat Key Vault parameters."
  }
}

run "platform_warning_null" {
  command = plan
  variables { platform_key_vault_expiry_warning_days = null }
  assert {
    condition     = jsonencode(local.policy_assignments_to_modify) == jsonencode(jsondecode(file("tests/fixtures/policy-assignments-baseline.json")))
    error_message = "Omitted/null must preserve the complete pre-change assignment contract, with no new mg-plat Key Vault parameters."
  }
}

run "platform_warning_30" {
  command = plan
  variables { platform_key_vault_expiry_warning_days = 30 }
  assert {
    condition = (
      jsondecode(local.policy_assignments_to_modify["mg-plat"].policy_assignments["Enforce-GR-KeyVault"].parameters.minimumKeysLifeDaysBeforeExpiry).value == 30 &&
      jsondecode(local.policy_assignments_to_modify["mg-plat"].policy_assignments["Enforce-GR-KeyVault"].parameters.minimumSecretsLifeDaysBeforeExpiry).value == 30 &&
      jsonencode(local.policy_assignments_to_modify["mg-plat"].policy_assignments["Enforce-GR-KeyVault"]) == jsonencode({
        parameters = {
          minimumKeysLifeDaysBeforeExpiry    = jsonencode({ value = 30 })
          minimumSecretsLifeDaysBeforeExpiry = jsonencode({ value = 30 })
        }
      })
    )
    error_message = "Only the two numeric warning parameters may be added at mg-plat; no effects, validity, certificates, HSM or enforcement override."
  }
  assert {
    condition = (
      jsonencode({ for scope, value in local.policy_assignments_to_modify : scope => value if scope != "mg-plat" }) ==
      jsonencode({ for scope, value in jsondecode(file("tests/fixtures/policy-assignments-baseline.json")) : scope => value if scope != "mg-plat" }) &&
      jsonencode({ for name, value in local.policy_assignments_to_modify["mg-plat"].policy_assignments : name => value if name != "Enforce-GR-KeyVault" }) ==
      jsonencode(jsondecode(file("tests/fixtures/policy-assignments-baseline.json"))["mg-plat"].policy_assignments)
    )
    error_message = "All other scopes and all existing mg-plat entries/parameters must remain identical to the pre-change contract."
  }
  assert {
    condition = (
      jsonencode(local.policy_assignments_to_modify["mg-lz"].policy_assignments["Enforce-GR-KeyVault"]) ==
      jsonencode({ parameters = { minimumSecretsLifeDaysBeforeExpiry = jsonencode({ value = 30 }) } })
    )
    error_message = "mg-lz must keep only its existing secrets warning override; its key threshold must remain unsupplied."
  }
}

run "platform_warning_positive_integer" {
  command = plan
  variables { platform_key_vault_expiry_warning_days = 1 }
  assert {
    condition     = alltrue([for p in values(local.policy_assignments_to_modify["mg-plat"].policy_assignments["Enforce-GR-KeyVault"].parameters) : jsondecode(p).value == 1])
    error_message = "Any positive integer is accepted and forwarded unchanged."
  }
}

run "reject_platform_warning_zero" {
  command = plan
  variables { platform_key_vault_expiry_warning_days = 0 }
  expect_failures = [var.platform_key_vault_expiry_warning_days]
}

run "reject_platform_warning_negative" {
  command = plan
  variables { platform_key_vault_expiry_warning_days = -1 }
  expect_failures = [var.platform_key_vault_expiry_warning_days]
}

run "reject_platform_warning_fractional" {
  command = plan
  variables { platform_key_vault_expiry_warning_days = 1.5 }
  expect_failures = [var.platform_key_vault_expiry_warning_days]
}
