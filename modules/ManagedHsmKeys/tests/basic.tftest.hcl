# All tests are plan-only with AzureRM mocked, including computed URI overrides.
override_resource {
  override_during = plan
  target          = azurerm_key_vault_managed_hardware_security_module_key.this["prod"]
  values = {
    id           = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-prod"
    versioned_id = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-prod/11111111111111111111111111111111"
  }
}

override_resource {
  override_during = plan
  target          = azurerm_key_vault_managed_hardware_security_module_key.this["nprd"]
  values = {
    id           = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-nprd"
    versioned_id = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-nprd/22222222222222222222222222222222"
  }
}

mock_provider "azurerm" {}

variables {
  managed_hsm_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/RG-Example/providers/Microsoft.KeyVault/managedHSMs/Hsm-Example"
}

run "default_empty" {
  command = plan
  assert {
    condition     = length(azurerm_key_vault_managed_hardware_security_module_key.this) == 0 && length(output.versionless_ids) == 0 && length(output.versioned_ids) == 0
    error_message = "Omitting keys must create no resource and return empty maps."
  }
}

run "explicit_empty" {
  command = plan
  variables { keys = {} }
  assert {
    condition     = length(azurerm_key_vault_managed_hardware_security_module_key.this) == 0
    error_message = "An empty map must not create a key."
  }
}

run "null_uses_empty_default" {
  command = plan
  variables { keys = null }
  assert {
    condition     = length(azurerm_key_vault_managed_hardware_security_module_key.this) == 0
    error_message = "A null map uses the nonnullable empty default."
  }
}

run "two_keys" {
  command = plan
  variables {
    keys = {
      prod = {
        name            = "cmk-example-prod"
        key_size        = 3072
        key_opts        = ["wrapKey", "unwrapKey"]
        expiration_date = "2028-12-16T23:59:59Z"
      }
      nprd = {
        name            = "cmk-example-nprd"
        key_size        = 2048
        key_opts        = ["encrypt", "decrypt"]
        expiration_date = "2028-02-29T12:00:00Z"
      }
    }
  }
  assert {
    condition     = toset(keys(azurerm_key_vault_managed_hardware_security_module_key.this)) == toset(["prod", "nprd"])
    error_message = "Stable map keys, not Azure names, must address the resources."
  }
  assert {
    condition = alltrue([for key, resource in azurerm_key_vault_managed_hardware_security_module_key.this :
      resource.managed_hsm_id == var.managed_hsm_id &&
      resource.key_type == "RSA-HSM" &&
      resource.name == var.keys[key].name &&
      resource.key_size == var.keys[key].key_size &&
      resource.key_opts == var.keys[key].key_opts &&
      resource.expiration_date == var.keys[key].expiration_date
    ])
    error_message = "Both keys must preserve the ARM ID casing, name, size, operations and explicit UTC expiration."
  }
  assert {
    condition = tomap(output.versionless_ids) == tomap({
      prod = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-prod"
      nprd = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-nprd"
      }) && tomap(output.versioned_ids) == tomap({
      prod = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-prod/11111111111111111111111111111111"
      nprd = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-nprd/22222222222222222222222222222222"
    })
    error_message = "Use id for versionless URIs and versioned_id for version URIs, without swapping or recomputing them."
  }
}

run "reordered_operations" {
  command = plan
  variables {
    keys = {
      prod = { name = "cmk-example-prod", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" }
      nprd = { name = "cmk-example-nprd", key_size = 2048, key_opts = ["decrypt", "encrypt"], expiration_date = "2028-02-29T12:00:00Z" }
    }
  }
  assert {
    condition     = output.versionless_ids == run.two_keys.versionless_ids && output.versioned_ids == run.two_keys.versioned_ids
    error_message = "Reordered operations must preserve the configured contract and both sets of output URIs."
  }
}
