# Pure mock plans; no apply, real state or sensitive material.
mock_provider "azuread" {}
mock_provider "azapi" {}
mock_provider "random" {}
mock_provider "time" {
  mock_resource "time_static" {
    override_during = plan
    defaults        = { id = "2026-10-22T00:00:00Z", rfc3339 = "2026-10-22T00:00:00Z" }
  }
  mock_resource "time_offset" {
    override_during = plan
    defaults        = { id = "2028-10-22T00:00:00Z", rfc3339 = "2028-10-22T00:00:00Z" }
  }
}
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      client_id       = "00000000-0000-0000-0000-000000000002"
    }
  }
  mock_data "azurerm_subscription" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000"
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      display_name    = "Offline fixture"
    }
  }
  mock_resource "azurerm_key_vault" {
    override_during = plan
    defaults = {
      id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net-prod-gwc-palo-in/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-in"
      vault_uri = "https://kv-net-prod-gwc-in.vault.azure.net/"
    }
  }
  mock_resource "azurerm_key_vault_key" {
    override_during = plan
    defaults = {
      id             = "https://kv-net-prod-gwc-in.vault.azure.net/keys/key-palo-in-disk-encryption/11111111111111111111111111111111"
      versionless_id = "https://kv-net-prod-gwc-in.vault.azure.net/keys/key-palo-in-disk-encryption"
      version        = "11111111111111111111111111111111"
    }
  }
  mock_resource "azurerm_disk_encryption_set" {
    override_during = plan
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net-prod-gwc-palo-in/providers/Microsoft.Compute/diskEncryptionSets/des-net-prod-gwc-palo-in"
      identity = {
        type         = "SystemAssigned"
        principal_id = "00000000-0000-0000-0000-000000000003"
        tenant_id    = "00000000-0000-0000-0000-000000000001"
        identity_ids = []
      }
      key_vault_key_url = "https://kv-net-prod-gwc-in.vault.azure.net/keys/key-palo-in-disk-encryption/11111111111111111111111111111111"
    }
  }
}
mock_provider "azurerm" {
  alias = "unknown"
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      client_id       = "00000000-0000-0000-0000-000000000002"
    }
  }
  mock_data "azurerm_subscription" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000"
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      display_name    = "Offline fixture"
    }
  }
}

run "legacy_vault" {
  command = plan
  module { source = "./tests/fixtures/vault" }
}

run "legacy_access" {
  command = plan
  module { source = "./tests/fixtures/access" }
}

run "legacy_key" {
  command = plan
  module { source = "./tests/fixtures/key" }
}

run "legacy_des" {
  command = plan
  module { source = "./tests/fixtures/des" }
}

run "foundation" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances
  }
  assert {
    condition     = length(module.appliances) == 0 && length(output.vm_ids) == 0 && output.external_public_ip_id == null && module.key.keys["disk"].key_type == "RSA" && module.key.keys["disk"].key_size == 2048 && output.key_versionless_id == jsondecode(file("tests/fixtures/platform.json")).key_uri
    error_message = "foundation contract failed."
  }
}

run "foundation_without_appliance_inputs" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
  }
  assert {
    condition     = length(module.appliances) == 0
    error_message = "foundation_without_appliance_inputs contract failed."
  }
}

run "null_flag" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances
    deploy_appliances    = null
  }
  assert {
    condition     = length(module.appliances) == 0
    error_message = "null_flag contract failed."
  }
}

run "enabled" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances
    deploy_appliances    = true
  }
  assert {
    condition     = length(module.appliances) == 1 && length(output.vm_ids) == 2 && length(output.external_load_balancer_rule_ids) == 0
    error_message = "enabled contract failed."
  }
}

run "enabled_without_facade" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = merge(jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances, { external_load_balancer = null })
    deploy_appliances    = true
  }
  assert {
    condition     = output.external_public_ip_id == null && length(output.vm_ids) == 2
    error_message = "enabled_without_facade contract failed."
  }
}

run "enabled_explicit_rules" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = merge(jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances, { external_load_balancer = merge(jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances.external_load_balancer, { rules = { https = { protocol = "Tcp", frontend_port = 443, backend_port = 8443 }, udp = { protocol = "Udp", frontend_port = 500, backend_port = 500 } } }) })
    deploy_appliances    = true
  }
  assert {
    condition     = length(output.external_load_balancer_rule_ids) == 2
    error_message = "enabled_explicit_rules contract failed."
  }
}

run "fresh_foundation_unknown_ids" {
  command = plan
  # An explicit providers map replaces automatic mock inheritance for ALL
  # providers. Keep every provider mocked, including on unauthenticated agents.
  providers = {
    azurerm = azurerm.unknown
    azuread = azuread
    azapi   = azapi
    time    = time
    random  = random
  }
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances
  }
}

run "fresh_enabled_unknown_ids" {
  command = plan
  providers = {
    azurerm = azurerm.unknown
    azuread = azuread
    azapi   = azapi
    time    = time
    random  = random
  }
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    appliances           = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances
    deploy_appliances    = true
  }
}

run "reject_missing_appliance_inputs" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.des
    deploy_appliances    = true
  }
  expect_failures = [var.deploy_appliances]
}

run "legacy_des_generated_name" {
  command = plan
  module { source = "./tests/fixtures/des_generated_name" }
}

run "foundation_generated_des_name" {
  command = plan
  variables {
    subscription_acronym = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.subscription_acronym
    environment          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.environment
    region_code          = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.region_code
    location             = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.location
    resource_group_name  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.resource_group_name
    tenant_id            = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tenant_id
    tags                 = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.tags
    deployer_object_id   = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.deployer_object_id
    vault                = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.vault
    key                  = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.key
    des                  = {}
    appliances           = jsondecode(file("tests/fixtures/platform.json")).stack_inputs.appliances
  }
  assert {
    condition     = module.des.name == "des-net-prod-gwc-palo-in"
    error_message = "foundation_generated_des_name contract failed."
  }
}
