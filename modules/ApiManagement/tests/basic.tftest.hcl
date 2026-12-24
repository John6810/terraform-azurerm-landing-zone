# All service operations, including the stateful apply/plan pair, are mocked.
# Naming uses only the local random provider; no Azure credentials are needed.
mock_provider "azurerm" {
  mock_resource "azurerm_api_management" {
    defaults = {
      id          = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
      gateway_url = "https://apim-example.azure-api.net"
    }
  }
}

variables {
  name                = "apim-example"
  resource_group_name = "rg-example"
  location            = "germanywestcentral"
  publisher_name      = "Example Organization"
  publisher_email     = "api-team@example.com"
  sku_name            = "StandardV2_1"
}

run "create_service" {
  command = apply

  assert {
    condition = (
      azurerm_api_management.this.name == "apim-example" &&
      azurerm_api_management.this.sku_name == "StandardV2_1" &&
      azurerm_api_management.this.location == "germanywestcentral" &&
      azurerm_api_management.this.publisher_name == "Example Organization" &&
      azurerm_api_management.this.publisher_email == "api-team@example.com"
    )
    error_message = "The native AzureRM service must receive the caller's configuration."
  }
  assert {
    condition = (
      azurerm_api_management.this.public_network_access_enabled &&
      azurerm_api_management.this.virtual_network_type == "None" &&
      length(azurerm_api_management.this.virtual_network_configuration) == 0 &&
      length(azurerm_api_management.this.identity) == 0 &&
      !local.classic_sku &&
      output.principal_id == null && output.tenant_id == null
    )
    error_message = "Default creation must not invent networking or identities or configure classic-only features."
  }
  assert {
    condition     = output.id == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example" && output.gateway_url == "https://apim-example.azure-api.net"
    error_message = "Service ID and HTTPS gateway URL must be exposed for independent composition."
  }
}

run "unchanged_service" {
  command = plan
  assert {
    condition     = output.id == run.create_service.id && output.gateway_url == run.create_service.gateway_url
    error_message = "An unchanged second plan must preserve the existing service identity and gateway URL."
  }
}

run "update_tags_in_place" {
  command = plan
  variables { tags = { Purpose = "Example" } }
  assert {
    condition     = output.id == run.create_service.id && azurerm_api_management.this.tags["Purpose"] == "Example"
    error_message = "Tags must update without replacing the service."
  }
}

run "disable_public_access_on_existing_service" {
  command = plan
  variables { public_network_access_enabled = false }
  assert {
    condition     = !azurerm_api_management.this.public_network_access_enabled && output.id == run.create_service.id
    error_message = "Public network access must remain a managed native attribute, with no lifecycle ignore."
  }
}

run "naming_convention" {
  command   = plan
  state_key = "naming"
  variables {
    name                 = null
    subscription_acronym = "app"
    environment          = "nprd"
    region_code          = "gwc"
    workload             = "portal"
  }
  assert {
    condition     = output.name == "apimappnprdgwcportal"
    error_message = "Naming must follow the pinned Naming primitive's APIM convention."
  }
}

run "standard_v2_outbound_integration" {
  command   = plan
  state_key = "standard_v2"
  variables {
    virtual_network_type = "External"
    virtual_network_configuration = {
      subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-network-example/providers/Microsoft.Network/virtualNetworks/vnet-example/subnets/apim-integration"
    }
    identity = { type = "SystemAssigned" }
  }
  assert {
    condition = (
      azurerm_api_management.this.virtual_network_type == "External" &&
      azurerm_api_management.this.virtual_network_configuration[0].subnet_id == var.virtual_network_configuration.subnet_id &&
      azurerm_api_management.this.identity[0].type == "SystemAssigned"
    )
    error_message = "StandardV2 integration must use the supplied subnet and identity type."
  }
}

run "classic_premium_internal" {
  command   = plan
  state_key = "premium"
  variables {
    sku_name             = "Premium_3"
    virtual_network_type = "Internal"
    virtual_network_configuration = {
      subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-network-example/providers/Microsoft.Network/virtualNetworks/vnet-example/subnets/apim-classic"
    }
    zones                = ["1", "2", "3"]
    public_ip_address_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-network-example/providers/Microsoft.Network/publicIPAddresses/pip-example"
    identity = {
      type         = "UserAssigned"
      identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-example"]
    }
  }
  assert {
    condition = (
      azurerm_api_management.this.virtual_network_type == "Internal" &&
      toset(azurerm_api_management.this.zones) == toset(["1", "2", "3"]) &&
      azurerm_api_management.this.public_ip_address_id == var.public_ip_address_id &&
      azurerm_api_management.this.identity[0].identity_ids == var.identity.identity_ids &&
      !azurerm_api_management.this.tenant_access[0].enabled &&
      output.principal_id == null
    )
    error_message = "Classic Premium must preserve caller-owned IP/subnet/UAMI IDs without creating them."
  }
}

run "consumption" {
  command   = plan
  state_key = "consumption"
  variables {
    sku_name                   = "Consumption_0"
    client_certificate_enabled = true
  }
  assert {
    condition     = azurerm_api_management.this.sku_name == "Consumption_0" && azurerm_api_management.this.client_certificate_enabled
    error_message = "Consumption capacity 0 and client certificates are supported."
  }
}

run "reject_invalid_name" {
  command = plan
  variables { name = "invalid_name" }
  expect_failures = [var.name]
}

run "single_character_name" {
  command   = plan
  state_key = "short_name"
  variables { name = "a" }
  assert {
    condition     = output.name == "a"
    error_message = "The module must accept valid native service names, including one character."
  }
}

run "reject_missing_naming" {
  command = plan
  variables { name = null }
  expect_failures = [var.name]
}

run "reject_empty_publisher" {
  command = plan
  variables { publisher_name = " " }
  expect_failures = [var.publisher_name]
}

run "reject_invalid_publisher_email" {
  command = plan
  variables { publisher_email = "not-an-email" }
  expect_failures = [var.publisher_email]
}

run "reject_invalid_sku" {
  command = plan
  variables { sku_name = "Unknown_1" }
  expect_failures = [var.sku_name]
}

run "reject_invalid_capacity" {
  command = plan
  variables { sku_name = "Consumption_1" }
  expect_failures = [var.sku_name]
}

run "reject_network_mode" {
  command = plan
  variables { virtual_network_type = "Private" }
  expect_failures = [var.virtual_network_type]
}

run "reject_missing_subnet" {
  command = plan
  variables { virtual_network_type = "External" }
  expect_failures = [var.virtual_network_type]
}

run "reject_subnet_without_network_mode" {
  command = plan
  variables {
    virtual_network_configuration = {
      subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-network-example/providers/Microsoft.Network/virtualNetworks/vnet-example/subnets/apim-integration"
    }
  }
  expect_failures = [var.virtual_network_type]
}

run "reject_invalid_subnet" {
  command = plan
  variables {
    virtual_network_type          = "External"
    virtual_network_configuration = { subnet_id = "invalid" }
  }
  expect_failures = [var.virtual_network_configuration]
}

run "reject_standard_v2_internal" {
  command = plan
  variables {
    virtual_network_type = "Internal"
    virtual_network_configuration = {
      subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-network-example/providers/Microsoft.Network/virtualNetworks/vnet-example/subnets/apim-integration"
    }
  }
  expect_failures = [var.virtual_network_type]
}

run "reject_uami_without_ids" {
  command = plan
  variables { identity = { type = "UserAssigned" } }
  expect_failures = [var.identity]
}

run "reject_unknown_identity_type" {
  command = plan
  variables { identity = { type = "Other" } }
  expect_failures = [var.identity]
}

run "reject_invalid_uami_id" {
  command = plan
  variables { identity = { type = "UserAssigned", identity_ids = ["invalid"] } }
  expect_failures = [var.identity]
}

run "reject_public_ip_for_v2" {
  command = plan
  variables { public_ip_address_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.Network/publicIPAddresses/pip-example" }
  expect_failures = [var.public_ip_address_id]
}

run "reject_zones_for_v2" {
  command = plan
  variables { zones = ["1"] }
  expect_failures = [var.zones]
}

run "reject_client_certificate_for_standard" {
  command = plan
  variables { client_certificate_enabled = true }
  expect_failures = [var.client_certificate_enabled]
}
