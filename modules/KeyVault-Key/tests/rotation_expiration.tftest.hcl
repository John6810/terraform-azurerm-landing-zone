# Attribute wiring is mocked here; check_rotation_expiration.py separately
# exercises the actual lifecycle with native AzureRM and synthetic local state.
mock_provider "azurerm" {
  mock_resource "azurerm_key_vault_key" {
    override_during = plan
    defaults = {
      id             = "https://kv-test.vault.azure.net/keys/cmk-in/11111111111111111111111111111111"
      versionless_id = "https://kv-test.vault.azure.net/keys/cmk-in"
      version        = "11111111111111111111111111111111"
    }
  }
}
mock_provider "time" {
  mock_resource "time_static" {
    override_during = plan
    defaults = {
      id      = "2030-01-01T00:00:00Z"
      rfc3339 = "2030-01-01T00:00:00Z"
    }
  }
  mock_resource "time_offset" {
    override_during = plan
    defaults = {
      id      = "2032-01-01T00:00:00Z"
      rfc3339 = "2032-01-01T00:00:00Z"
    }
  }
}

variables {
  tags = { Owner = "Platform" }
  keys = {
    in = {
      name                        = "cmk-in"
      key_vault_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
      key_type                    = "RSA"
      key_size                    = 4096
      key_opts                    = ["wrapKey", "unwrapKey"]
      expiration_date             = "2030-04-01T00:00:00Z"
      rotation_manages_expiration = true
      tags                        = { Workload = "IN" }
      rotation_policy = {
        expire_after         = "P90D"
        notify_before_expiry = "P30D"
        automatic            = { time_after_creation = "P30D" }
      }
    }
  }
}

run "rotation_owned_creation" {
  command = plan
  assert {
    condition     = length(azurerm_key_vault_key.this) == 0 && length(azurerm_key_vault_key.rotation_managed) == 1
    error_message = "Opt-in must create only the dedicated key address."
  }
  assert {
    condition     = azurerm_key_vault_key.rotation_managed["in"].expiration_date == "2030-04-01T00:00:00Z"
    error_message = "The explicitly supplied expiration must be honored at creation."
  }
  assert {
    condition     = azurerm_key_vault_key.rotation_managed["in"].rotation_policy[0].expire_after == "P90D" && azurerm_key_vault_key.rotation_managed["in"].rotation_policy[0].notify_before_expiry == "P30D" && azurerm_key_vault_key.rotation_managed["in"].rotation_policy[0].automatic[0].time_after_creation == "P30D"
    error_message = "P30D/P90D policy must remain managed independently of the initial expiration."
  }
  assert {
    condition     = toset(azurerm_key_vault_key.rotation_managed["in"].key_opts) == toset(["wrapKey", "unwrapKey"]) && azurerm_key_vault_key.rotation_managed["in"].tags.Owner == "Platform" && azurerm_key_vault_key.rotation_managed["in"].tags.Workload == "IN"
    error_message = "Operations and both tag scopes must remain managed."
  }
  assert {
    condition     = output.ids["in"] == azurerm_key_vault_key.rotation_managed["in"].id && output.versionless_ids["in"] == azurerm_key_vault_key.rotation_managed["in"].versionless_id && output.versions["in"] == azurerm_key_vault_key.rotation_managed["in"].version && output.names["in"] == "cmk-in" && output.keys["in"].expiration_date == "2030-04-01T00:00:00Z"
    error_message = "All outputs must retain the caller's stable map key."
  }
}

run "rotation_owned_default_initial_expiration" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = null
        rotation_manages_expiration = true
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
    }
  }
  assert {
    condition     = azurerm_key_vault_key.rotation_managed["in"].expiration_date == "2032-01-01T00:00:00Z"
    error_message = "rotation_owned_default_initial_expiration contract failed."
  }
}

run "explicit_false_uses_legacy" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = false
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
    }
  }
  assert {
    condition     = length(azurerm_key_vault_key.this) == 1 && length(azurerm_key_vault_key.rotation_managed) == 0 && azurerm_key_vault_key.this["in"].expiration_date == "2030-04-01T00:00:00Z" && output.versions["in"] == azurerm_key_vault_key.this["in"].version
    error_message = "explicit_false_uses_legacy contract failed."
  }
}

run "explicit_null_uses_legacy" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = null
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
    }
  }
  assert {
    condition     = length(azurerm_key_vault_key.this) == 1 && length(azurerm_key_vault_key.rotation_managed) == 0 && azurerm_key_vault_key.this["in"].expiration_date == "2030-04-01T00:00:00Z" && output.versions["in"] == azurerm_key_vault_key.this["in"].version
    error_message = "explicit_null_uses_legacy contract failed."
  }
}

run "mixed_modes" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = true
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
      legacy = {
        name         = "cmk-legacy"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = false
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
    }
  }
  assert {
    condition     = length(azurerm_key_vault_key.this) == 1 && length(azurerm_key_vault_key.rotation_managed) == 1 && toset(keys(output.ids)) == toset(["in", "legacy"]) && output.names["in"] == "cmk-in" && output.names["legacy"] == "cmk-legacy" && toset(keys(output.versions)) == toset(["in", "legacy"])
    error_message = "mixed_modes contract failed."
  }
}

run "changed_rotation_policy" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = true
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P45D"
          }
        }
      }
    }
  }
  assert {
    condition     = azurerm_key_vault_key.rotation_managed["in"].rotation_policy[0].automatic[0].time_after_creation == "P45D"
    error_message = "changed_rotation_policy contract failed."
  }
}

run "changed_operations" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey",
          "encrypt"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = true
        tags = {
          Workload = "IN"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
    }
  }
  assert {
    condition     = contains(azurerm_key_vault_key.rotation_managed["in"].key_opts, "encrypt")
    error_message = "changed_operations contract failed."
  }
}

run "changed_tags" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = true
        tags = {
          Workload   = "IN"
          CostCenter = "Security"
        }
        rotation_policy = {
          expire_after         = "P90D"
          notify_before_expiry = "P30D"
          automatic = {
            time_after_creation = "P30D"
          }
        }
      }
    }
  }
  assert {
    condition     = azurerm_key_vault_key.rotation_managed["in"].tags.CostCenter == "Security"
    error_message = "changed_tags contract failed."
  }
}

run "reject_missing_rotation_lifetime" {
  command = plan
  variables {
    keys = {
      in = {
        name         = "cmk-in"
        key_vault_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
        key_type     = "RSA"
        key_size     = 4096
        key_opts = [
          "wrapKey",
          "unwrapKey"
        ]
        expiration_date             = "2030-04-01T00:00:00Z"
        rotation_manages_expiration = true
        tags = {
          Workload = "IN"
        }
        rotation_policy = null
      }
    }
  }
  expect_failures = [var.keys]
}

run "empty_map" {
  command = plan
  variables { keys = {} }
  assert {
    condition     = length(azurerm_key_vault_key.this) == 0 && length(azurerm_key_vault_key.rotation_managed) == 0 && length(output.ids) == 0 && length(output.versionless_ids) == 0 && length(output.versions) == 0 && length(output.keys) == 0
    error_message = "An empty map must not create a key or expose an entry."
  }
}
