# Plan-only mocks verify input forwarding, not live scanner access or adoption.
mock_provider "azurerm" {}
mock_provider "time" {}
variables {
  name                = "stidentitytest001"
  location            = "germanywestcentral"
  resource_group_name = "test"
}

run "default_network_and_queue_unchanged" {
  command = plan
  assert {
    condition     = length(azurerm_storage_account.this.network_rules[0].private_link_access) == 0 && azurerm_storage_account.this.network_rules[0].default_action == "Deny"
    error_message = "Default network rules must remain unchanged and add no resource-instance rule."
  }
  assert {
    condition = (
      output.queue_logging.version == "1.0" &&
      output.queue_logging.retention_policy_days == 10 &&
      output.queue_logging.read && output.queue_logging.write && output.queue_logging.delete
    )
    error_message = "Queue logging must keep its enabled default and ten-day retention."
  }
}

run "legacy_network_rules_no_resource_instances" {
  command = plan
  variables {
    network_rules = { default_action = "Deny", bypass = ["AzureServices"], ip_rules = ["203.0.113.10"] }
  }
  assert {
    condition     = length(azurerm_storage_account.this.network_rules[0].private_link_access) == 0 && azurerm_storage_account.this.network_rules[0].ip_rules == toset(["203.0.113.10"]) && azurerm_storage_account.this.network_rules[0].bypass == toset(["AzureServices"])
    error_message = "Existing network-rule objects must default to zero resource-instance rules without changing IP or bypass settings."
  }
}

run "null_network_rules" {
  command = plan
  variables {
    network_rules = null
  }
  assert {
    condition     = length(azurerm_storage_account.this.network_rules) == 0
    error_message = "Null network_rules must keep omitting the whole firewall block."
  }
}

run "null_access_list_defaults_empty" {
  command = plan
  variables {
    network_rules = { default_action = "Deny", private_link_access = null }
  }
  assert {
    condition     = length(azurerm_storage_account.this.network_rules[0].private_link_access) == 0
    error_message = "An explicit null access list must use the empty optional default."
  }
}

run "forward_multiple_resource_instances" {
  command = plan
  variables {
    network_rules = {
      default_action             = "Deny"
      bypass                     = ["AzureServices"]
      ip_rules                   = ["203.0.113.10"]
      virtual_network_subnet_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Network/virtualNetworks/test/subnets/storage"]
      private_link_access = [
        { endpoint_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Security/datascanners/storageDataScanner", endpoint_tenant_id = "11111111-1111-1111-1111-111111111111" },
        { endpoint_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Synapse/workspaces/test" }
      ]
    }
  }
  assert {
    condition     = length(azurerm_storage_account.this.network_rules[0].private_link_access) == 2 && azurerm_storage_account.this.network_rules[0].private_link_access[0].endpoint_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Security/datascanners/storageDataScanner" && azurerm_storage_account.this.network_rules[0].private_link_access[0].endpoint_tenant_id == "11111111-1111-1111-1111-111111111111" && azurerm_storage_account.this.network_rules[0].private_link_access[1].endpoint_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Synapse/workspaces/test"
    error_message = "All resource-instance entries must reach the native provider block with exact IDs and the explicit tenant."
  }
  assert {
    condition     = var.network_rules.private_link_access[1].endpoint_tenant_id == null
    error_message = "Omitting tenant must leave it null for the provider default; the module must not invent a tenant."
  }
  assert {
    condition     = azurerm_storage_account.this.network_rules[0].default_action == "Deny" && azurerm_storage_account.this.network_rules[0].bypass == toset(["AzureServices"]) && azurerm_storage_account.this.network_rules[0].ip_rules == toset(["203.0.113.10"]) && azurerm_storage_account.this.network_rules[0].virtual_network_subnet_ids == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Network/virtualNetworks/test/subnets/storage"])
    error_message = "Resource-instance forwarding must preserve all other firewall settings."
  }
}

run "existing_scanner_with_queue_disabled" {
  command = plan
  variables {
    queue_logging_enabled     = false
    shared_access_key_enabled = false
    allowed_copy_scope        = "AAD"
    network_rules = {
      default_action      = "Deny"
      bypass              = ["AzureServices"]
      private_link_access = [{ endpoint_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Security/datascanners/storageDataScanner", endpoint_tenant_id = "11111111-1111-1111-1111-111111111111" }]
    }
  }
  assert {
    condition     = length(azurerm_storage_account_queue_properties.this) == 0 && length(azurerm_storage_account.this.network_rules[0].private_link_access) == 1 && azurerm_storage_account.this.network_rules[0].private_link_access[0].endpoint_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Security/datascanners/storageDataScanner" && azurerm_storage_account.this.network_rules[0].private_link_access[0].endpoint_tenant_id == "11111111-1111-1111-1111-111111111111"
    error_message = "Disabling Queue Analytics must retain the supplied existing scanner network rule."
  }
  assert {
    condition     = !azurerm_storage_account.this.shared_access_key_enabled && azurerm_storage_account.this.allowed_copy_scope == "AAD" && !azurerm_storage_account.this.public_network_access_enabled
    error_message = "Preserve the consumer auth/copy settings and private-by-default network posture."
  }
}

run "custom_queue_retention" {
  command = plan
  override_resource {
    target          = azurerm_storage_account.this
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.Storage/storageAccounts/stexample"
    }
  }
  variables {
    queue_logging_enabled        = true
    queue_logging_retention_days = 37
  }
  assert {
    condition     = azurerm_storage_account_queue_properties.this[0].logging[0].retention_policy_days == 37
    error_message = "Non-default Queue retention must reach the provider unchanged."
  }
  assert {
    condition     = azurerm_storage_account_queue_properties.this[0].storage_account_id == azurerm_storage_account.this.id
    error_message = "Queue service properties must target the owning storage account's ARM ID."
  }
}
