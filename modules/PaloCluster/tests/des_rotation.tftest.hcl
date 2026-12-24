mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = {
      output = {
        properties = {
          keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/11111111111111111111111111111111"
          attributes        = { enabled = true, exp = null }
        }
      }
    }
  }
}

# Plan-only fixtures. The JSON contract check inspects the actual nested vault
# and compares every resource across modes, including keys, DES, VMs and RBAC.
mock_provider "azurerm" {
  mock_resource "azurerm_key_vault_key" {
    override_during = plan
    defaults = {
      id             = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/11111111111111111111111111111111"
      version        = "11111111111111111111111111111111"
      versionless_id = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption"
      # Stabilize generated read-only mock fields for whole-plan comparisons.
      resource_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-test/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge/keys/key-palo-edge-disk-encryption/versions/11111111111111111111111111111111"
      resource_versionless_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-test/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge/keys/key-palo-edge-disk-encryption"
      curve                   = ""
      e                       = ""
      n                       = ""
      x                       = ""
      y                       = ""
      public_key_openssh      = ""
      public_key_pem          = ""
    }
  }

  mock_data "azurerm_client_config" {
    defaults = {
      client_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      tenant_id       = "00000000-0000-0000-0000-000000000003"
      subscription_id = "00000000-0000-0000-0000-000000000000"
    }
  }
  mock_data "azurerm_subscription" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000"
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000003"
      display_name    = "Mock subscription"
    }
  }
}
mock_provider "time" {
  mock_resource "time_offset" {
    override_during = plan
    defaults = {
      rfc3339      = "2099-12-31T00:00:00Z"
      id           = "2097-12-31T00:00:00Z"
      base_rfc3339 = "2097-12-31T00:00:00Z"
    }
  }
}
mock_provider "random" {}

variables {
  name                 = "lb-palo-test-trust"
  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "palo-edge"
  location             = "germanywestcentral"
  resource_group_name  = "rg-palo-test"

  subnet_mgmt_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-mgmt"
  subnet_trust_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-trust"
  subnet_untrust_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-untrust"
  ilb_frontend_ip   = "10.0.0.10"
  firewalls = {
    fw-01 = { mgmt_ip = "10.0.1.10", untrust_ip = "10.0.3.10", trust_ip = "10.0.2.10", zone = "1" }
    fw-02 = { mgmt_ip = "10.0.1.11", untrust_ip = "10.0.3.11", trust_ip = "10.0.2.11", zone = "2" }
  }
  enable_disk_encryption = true
  kv_allowed_ips         = ["192.0.2.10/32"]
  kv_admin_principal_ids = ["00000000-0000-0000-0000-000000000004"]
  kv_secrets_readers     = ["00000000-0000-0000-0000-000000000005"]
}

run "rotation_default" {
  command = plan

  assert {
    condition     = azurerm_key_vault_key.des[0].rotation_policy[0].expire_after == "P2Y" && azurerm_key_vault_key.des[0].rotation_policy[0].notify_before_expiry == "P30D" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_before_expiry == "P30D" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_after_creation == null && azurerm_key_vault_key.des[0].expiration_date == time_offset.des_key_expiry[0].rfc3339 && length(data.azapi_resource.des_key_metadata) == 0
    error_message = "Defaults must preserve the historical policy/anchor and create no metadata read."
  }
  assert {
    condition     = azurerm_key_vault_key.des[0].name == "key-palo-edge-disk-encryption" && azurerm_key_vault_key.des[0].key_type == "RSA" && azurerm_key_vault_key.des[0].key_size == 2048 && azurerm_disk_encryption_set.this[0].auto_key_rotation_enabled && azurerm_disk_encryption_set.this[0].key_vault_key_id == azurerm_key_vault_key.des[0].versionless_id && length(azurerm_linux_virtual_machine.this) == 2
    error_message = "Key identity, DES automatic adoption and both VMs must remain unchanged."
  }
}

run "rotation_null" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy     = null
    disk_encryption_key_expiration_adoption = null
  }

  assert {
    condition     = azurerm_key_vault_key.des[0].rotation_policy[0].expire_after == "P2Y" && azurerm_key_vault_key.des[0].rotation_policy[0].notify_before_expiry == "P30D" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_before_expiry == "P30D" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_after_creation == null && azurerm_key_vault_key.des[0].expiration_date == time_offset.des_key_expiry[0].rfc3339 && length(data.azapi_resource.des_key_metadata) == 0
    error_message = "Defaults must preserve the historical policy/anchor and create no metadata read."
  }
  assert {
    condition     = azurerm_key_vault_key.des[0].name == "key-palo-edge-disk-encryption" && azurerm_key_vault_key.des[0].key_type == "RSA" && azurerm_key_vault_key.des[0].key_size == 2048 && azurerm_disk_encryption_set.this[0].auto_key_rotation_enabled && azurerm_disk_encryption_set.this[0].key_vault_key_id == azurerm_key_vault_key.des[0].versionless_id && length(azurerm_linux_virtual_machine.this) == 2
    error_message = "Key identity, DES automatic adoption and both VMs must remain unchanged."
  }
}

run "adopt_current_without_expiration" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  assert {
    condition     = azurerm_key_vault_key.des[0].expiration_date == "2099-03-31T00:00:00Z" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_after_creation == "P30D" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_before_expiry == null && azurerm_key_vault_key.des[0].rotation_policy[0].expire_after == "P90D" && azurerm_key_vault_key.des[0].rotation_policy[0].notify_before_expiry == "P30D"
    error_message = "Adoption must set the exact future date and P30D/P90D creation-based policy."
  }
  assert {
    condition     = local.des_rotation_days.expire_after.min - local.des_rotation_days.time_after_creation.max == 60
    error_message = "The requested schedule must retain a 60-day margin."
  }
  assert {
    condition     = data.azapi_resource.des_key_metadata[0].type == "Microsoft.KeyVault/vaults/keys@2024-11-01" && endswith(data.azapi_resource.des_key_metadata[0].resource_id, "/vaults/kv-net-prod-gwc-edge/keys/key-palo-edge-disk-encryption")
    error_message = "Read only current metadata of the existing DES key."
  }
  assert {
    condition     = azurerm_key_vault_key.des[0].name == "key-palo-edge-disk-encryption" && azurerm_key_vault_key.des[0].key_type == "RSA" && azurerm_key_vault_key.des[0].key_size == 2048 && azurerm_disk_encryption_set.this[0].auto_key_rotation_enabled && azurerm_disk_encryption_set.this[0].key_vault_key_id == azurerm_key_vault_key.des[0].versionless_id && length(azurerm_linux_virtual_machine.this) == 2
    error_message = "Key identity, DES automatic adoption and both VMs must remain unchanged."
  }
}

run "after_external_rotation" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }
  override_data {
    target = data.azapi_resource.des_key_metadata[0]
    values = { output = {
      properties = {
        keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/22222222222222222222222222222222",
        attributes = {
          enabled = true,
          exp     = 4110220800
        }
      }
    } }
  }

  assert {
    condition     = azurerm_key_vault_key.des[0].expiration_date == "2100-04-01T00:00:00Z" && azurerm_key_vault_key.des[0].expiration_date != var.disk_encryption_key_expiration_adoption.expiration_date
    error_message = "A rotated version must keep its observed expiration, never the initial adoption date."
  }
  assert {
    condition     = azurerm_key_vault_key.des[0].version == "11111111111111111111111111111111" && local.des_observed_key_version == "22222222222222222222222222222222"
    error_message = "Version selection must use current metadata, not AzureRM stale version fields."
  }
  assert {
    condition     = azurerm_key_vault_key.des[0].name == "key-palo-edge-disk-encryption" && azurerm_key_vault_key.des[0].key_type == "RSA" && azurerm_key_vault_key.des[0].key_size == 2048 && azurerm_disk_encryption_set.this[0].auto_key_rotation_enabled && azurerm_disk_encryption_set.this[0].key_vault_key_id == azurerm_key_vault_key.des[0].versionless_id && length(azurerm_linux_virtual_machine.this) == 2
    error_message = "Key identity, DES automatic adoption and both VMs must remain unchanged."
  }
}

run "old_adoption_date_after_rotation" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2000-01-01T00:00:00Z"
    }
  }
  override_data {
    target = data.azapi_resource.des_key_metadata[0]
    values = { output = {
      properties = {
        keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/22222222222222222222222222222222",
        attributes = {
          enabled = true,
          exp     = 4110220800
        }
      }
    } }
  }

  assert {
    condition     = azurerm_key_vault_key.des[0].expiration_date == "2100-04-01T00:00:00Z"
    error_message = "An old adoption date must not block or overwrite a healthy later version."
  }
}

run "before_expiry_strategy" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_before_expiry   = "P60D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  assert {
    condition     = azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_before_expiry == "P60D" && azurerm_key_vault_key.des[0].rotation_policy[0].automatic[0].time_after_creation == null
    error_message = "Before-expiry strategy must remain exclusive and correctly forwarded."
  }
}

run "disabled_encryption" {
  command = plan
  variables {
    enable_disk_encryption = false
    admin_password         = "Offline-Test-Password-42!"
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
  }

  assert {
    condition     = length(azurerm_key_vault_key.des) == 0 && length(data.azapi_resource.des_key_metadata) == 0
    error_message = "Disabled encryption must create neither key nor metadata read."
  }
}

run "reject_double_strategy" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D",
      time_before_expiry   = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_missing_strategy" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = null
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_too_frequent" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P6D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_insufficient_margin" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P89D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_short_validity" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P27D"
      notify_before_expiry = "P7D"
      time_before_expiry   = "P7D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111"
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_rotation_after_expiry" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P100D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_notification_after_expiry" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P100D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_invalid_duration" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "90 days",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_zero_duration" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P0D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_null_validity" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = null,
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_null_notification" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = null,
      time_after_creation  = "P30D"
    }
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_policy_without_adoption" {
  command = plan
  variables {
    disk_encryption_key_rotation_policy = {
      expire_after         = "P90D",
      notify_before_expiry = "P30D",
      time_after_creation  = "P30D"
    }
  }

  expect_failures = [var.disk_encryption_key_rotation_policy]
}

run "reject_invalid_version" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "latest",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_expiration_adoption]
}

run "reject_null_version" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = null,
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_expiration_adoption]
}

run "reject_invalid_date" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-02-31T00:00:00Z"
    }
  }

  expect_failures = [var.disk_encryption_key_expiration_adoption]
}

run "reject_null_date" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = null
    }
  }

  expect_failures = [var.disk_encryption_key_expiration_adoption]
}

run "reject_past_adoption_date" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2000-01-01T00:00:00Z"
    }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_rotated_missing_expiry" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }
  override_data {
    target = data.azapi_resource.des_key_metadata[0]
    values = { output = {
      properties = {
        keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/22222222222222222222222222222222",
        attributes = {
          enabled = true,
          exp     = null
        }
      }
    } }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_rotated_expired" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }
  override_data {
    target = data.azapi_resource.des_key_metadata[0]
    values = { output = {
      properties = {
        keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/22222222222222222222222222222222",
        attributes = {
          enabled = true,
          exp     = 946684800
        }
      }
    } }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_disabled_version" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }
  override_data {
    target = data.azapi_resource.des_key_metadata[0]
    values = { output = {
      properties = {
        keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption/22222222222222222222222222222222",
        attributes = {
          enabled = false,
          exp     = 4110220800
        }
      }
    } }
  }

  expect_failures = [azurerm_key_vault_key.des]
}

run "reject_invalid_metadata_version" {
  command = plan
  variables {
    disk_encryption_key_expiration_adoption = {
      version         = "11111111111111111111111111111111",
      expiration_date = "2099-03-31T00:00:00Z"
    }
  }
  override_data {
    target = data.azapi_resource.des_key_metadata[0]
    values = { output = {
      properties = {
        keyUriWithVersion = "https://kv-net-prod-gwc-edge.vault.azure.net/keys/key-palo-edge-disk-encryption",
        attributes = {
          enabled = true,
          exp     = 4110220800
        }
      }
    } }
  }

  expect_failures = [azurerm_key_vault_key.des]
}
