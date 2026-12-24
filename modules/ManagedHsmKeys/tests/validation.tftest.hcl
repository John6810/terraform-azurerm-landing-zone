mock_provider "azurerm" {}
variables {
  managed_hsm_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example/providers/Microsoft.KeyVault/managedHSMs/hsm-example"
}

run "empty_name" {
  command = plan
  variables { keys = { invalid = { name = "", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "blank_name" {
  command = plan
  variables { keys = { invalid = { name = "   ", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "invalid_name_characters" {
  command = plan
  variables { keys = { invalid = { name = "cmk_example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "null_name" {
  command = plan
  variables { keys = { invalid = { name = null, key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "name_too_long" {
  command = plan
  variables { keys = { invalid = { name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "unsupported_size" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 4096, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "fractional_size" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 2048.5, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "null_size" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = null, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "empty_operations" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = [], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "unknown_operation" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["read"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "operation_case" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["WrapKey"], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "null_operations" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = null, expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "null_operation" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["wrapKey", null], expiration_date = "2028-12-16T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "null_expiration" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = null } } }
  expect_failures = [var.keys]
}

run "invalid_calendar_date" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2027-02-29T23:59:59Z" } } }
  expect_failures = [var.keys]
}

run "missing_timezone" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59" } } }
  expect_failures = [var.keys]
}

run "offset_expiration" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59+01:00" } } }
  expect_failures = [var.keys]
}

run "fractional_expiration" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59.500Z" } } }
  expect_failures = [var.keys]
}

run "non_rfc3339_expiration" {
  command = plan
  variables { keys = { invalid = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "16/12/2028" } } }
  expect_failures = [var.keys]
}

run "case_insensitive_duplicate_names" {
  command = plan
  variables {
    keys = {
      first  = { name = "cmk-example", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" }
      second = { name = "CMK-EXAMPLE", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" }
    }
  }
  expect_failures = [var.keys]
}
run "null_key_object" {
  command = plan
  variables { keys = { invalid = null } }
  expect_failures = [var.keys]
}
run "hsm_data_plane_uri_rejected" {
  command = plan
  variables { managed_hsm_id = "https://hsm-example.managedhsm.azure.net" }
  expect_failures = [var.managed_hsm_id]
}
run "wrong_arm_resource_type" {
  command = plan
  variables { managed_hsm_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example/providers/Microsoft.KeyVault/vaults/kv-example" }
  expect_failures = [var.managed_hsm_id]
}
run "invalid_subscription_id" {
  command = plan
  variables { managed_hsm_id = "/subscriptions/invalid/resourceGroups/rg-example/providers/Microsoft.KeyVault/managedHSMs/hsm-example" }
  expect_failures = [var.managed_hsm_id]
}
run "valid_name_boundaries_and_operations" {
  command = plan
  variables {
    keys = {
      shortest = { name = "7", key_size = 3072, key_opts = ["decrypt", "encrypt", "sign", "unwrapKey", "verify", "wrapKey", "import"], expiration_date = "2028-12-16T23:59:59Z" }
      longest  = { name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", key_size = 3072, key_opts = ["unwrapKey", "wrapKey"], expiration_date = "2028-12-16T23:59:59Z" }
    }
  }
  assert {
    condition     = length(azurerm_key_vault_managed_hardware_security_module_key.this) == 2 && length(azurerm_key_vault_managed_hardware_security_module_key.this["shortest"].key_opts) == 7
    error_message = "Azure permits numeric names, 127-character names and all seven AzureRM operations."
  }
}
