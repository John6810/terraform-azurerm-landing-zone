# All resource IDs remain unknown at plan time. Only local identity metadata
# and the time anchor are mocked to deterministic values.
mock_provider "azurerm" {
  mock_data "azurerm_public_ip" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku = "Standard", allocation_method = "Static", ip_version = "IPv4", location = "westeurope", zones = ["1", "2", "3"], ip_address = "203.0.113.10" }
  }
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      client_id       = "00000000-0000-0000-0000-000000000003"
    }
  }
}
mock_provider "time" {
  mock_resource "time_static" {
    override_during = plan
    defaults        = { id = "2026-10-23T00:00:00Z", rfc3339 = "2026-10-23T00:00:00Z" }
  }
}
mock_provider "random" {}

variables {
  existing_public_ip   = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku_tier = "Regional" }
  subscription_acronym = jsondecode(file("tests/fixtures/gateway.json")).subscription_acronym
  environment          = jsondecode(file("tests/fixtures/gateway.json")).environment
  region_code          = jsondecode(file("tests/fixtures/gateway.json")).region_code
  workload             = jsondecode(file("tests/fixtures/gateway.json")).workload
  location             = jsondecode(file("tests/fixtures/gateway.json")).location
  resource_group_name  = jsondecode(file("tests/fixtures/gateway.json")).resource_group_name
  tags                 = jsondecode(file("tests/fixtures/gateway.json")).tags
  identity_id          = jsondecode(file("tests/fixtures/gateway.json")).identity_id
  configuration        = jsondecode(file("tests/fixtures/gateway.json")).configuration
}
run "external_public_ip" {
  command = plan
  assert {
    condition     = length(azurerm_public_ip.this) == 0 && output.public_ip_id == var.existing_public_ip.id && output.public_ip_address == "203.0.113.10" && one(azurerm_application_gateway.this.frontend_ip_configuration).public_ip_address_id == var.existing_public_ip.id
    error_message = "An external IP must be read and referenced exactly, without creating an owned IP."
  }
}

run "external_name_unspecified" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { public_ip_name = null }) }
}

run "gateway_zone_subset" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { availability_zones = ["2"] }) }
}

run "external_input_null" {
  command = plan
  variables { existing_public_ip = null }
  assert {
    condition     = length(azurerm_public_ip.this) == 1 && length(data.azurerm_public_ip.existing) == 0
    error_message = "Null must preserve internal ownership."
  }
}

run "reject_invalid_external_id" {
  command = plan
  variables { existing_public_ip = { id = "not-an-id", sku_tier = "Regional" } }
  expect_failures = [var.existing_public_ip]
}

run "reject_null_external_id" {
  command = plan
  variables { existing_public_ip = { id = null, sku_tier = "Regional" } }
  expect_failures = [var.existing_public_ip]
}

run "reject_foreign_subscription" {
  command = plan
  variables { existing_public_ip = { id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku_tier = "Regional" } }
  expect_failures = [var.existing_public_ip]
}

run "reject_external_name_conflict" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { public_ip_name = "pip-other" }) }
  expect_failures = [var.existing_public_ip]
}

run "reject_actual_sku" {
  command = plan
  override_data {
    target = data.azurerm_public_ip.existing[0]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku = "Basic", allocation_method = "Static", ip_version = "IPv4", location = "westeurope", zones = ["1", "2", "3"], ip_address = "203.0.113.10" }
  }
  expect_failures = [data.azurerm_public_ip.existing[0]]
}

run "reject_declared_global_tier" {
  command = plan
  variables {
    existing_public_ip = {
      id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf"
      sku_tier = "Global"
    }
  }
  expect_failures = [var.existing_public_ip]
}

run "reject_actual_allocation_method" {
  command = plan
  override_data {
    target = data.azurerm_public_ip.existing[0]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku = "Standard", allocation_method = "Dynamic", ip_version = "IPv4", location = "westeurope", zones = ["1", "2", "3"], ip_address = "203.0.113.10" }
  }
  expect_failures = [data.azurerm_public_ip.existing[0]]
}

run "reject_actual_ip_version" {
  command = plan
  override_data {
    target = data.azurerm_public_ip.existing[0]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku = "Standard", allocation_method = "Static", ip_version = "IPv6", location = "westeurope", zones = ["1", "2", "3"], ip_address = "203.0.113.10" }
  }
  expect_failures = [data.azurerm_public_ip.existing[0]]
}

run "reject_actual_location" {
  command = plan
  override_data {
    target = data.azurerm_public_ip.existing[0]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku = "Standard", allocation_method = "Static", ip_version = "IPv4", location = "eastus", zones = ["1", "2", "3"], ip_address = "203.0.113.10" }
  }
  expect_failures = [data.azurerm_public_ip.existing[0]]
}

run "reject_actual_zones" {
  command = plan
  override_data {
    target = data.azurerm_public_ip.existing[0]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", sku = "Standard", allocation_method = "Static", ip_version = "IPv4", location = "westeurope", zones = ["1"], ip_address = "203.0.113.10" }
  }
  expect_failures = [data.azurerm_public_ip.existing[0]]
}

run "reject_actual_id" {
  command = plan
  override_data {
    target = data.azurerm_public_ip.existing[0]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-other", sku = "Standard", allocation_method = "Static", ip_version = "IPv4", location = "westeurope", zones = ["1", "2", "3"], ip_address = "203.0.113.10" }
  }
  expect_failures = [data.azurerm_public_ip.existing[0]]
}
