# All resource IDs remain unknown at plan time. Only local identity metadata
# and the time anchor are mocked to deterministic values.
mock_provider "azurerm" {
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
mock_provider "azuread" {}
mock_provider "azapi" {}
variables {
  subscription_acronym = jsondecode(file("tests/fixtures/foundation.json")).subscription_acronym
  environment          = jsondecode(file("tests/fixtures/foundation.json")).environment
  region_code          = jsondecode(file("tests/fixtures/foundation.json")).region_code
  workload             = jsondecode(file("tests/fixtures/foundation.json")).workload
  location             = jsondecode(file("tests/fixtures/foundation.json")).location
  resource_group_name  = jsondecode(file("tests/fixtures/foundation.json")).resource_group_name
  tags                 = jsondecode(file("tests/fixtures/foundation.json")).tags
  tenant_id            = jsondecode(file("tests/fixtures/foundation.json")).tenant_id
  vault                = jsondecode(file("tests/fixtures/foundation.json")).vault
  identity             = jsondecode(file("tests/fixtures/foundation.json")).identity
  diagnostics          = jsondecode(file("tests/fixtures/foundation.json")).diagnostics
}
run "reservation_explicit_null" {
  command = plan
  variables {
    public_ip = null
    gateway   = null
  }
}

run "reservation_unknown_ids" {
  command = plan
  variables { public_ip = { name = "pip-example-waf", availability_zones = ["1", "2", "3"], tags = { Purpose = "Reservation", Component = "frontend" } } }
  assert {
    condition     = length(azurerm_public_ip.this) == 1 && length(module.gateway) == 0 && output.application_gateway_id == null && output.waf_policy_id == null && azurerm_public_ip.this[0].sku == "Standard" && azurerm_public_ip.this[0].sku_tier == "Regional" && azurerm_public_ip.this[0].allocation_method == "Static" && azurerm_public_ip.this[0].ip_version == "IPv4" && azurerm_public_ip.this[0].zones == toset(["1", "2", "3"]) && azurerm_public_ip.this[0].tags == merge(var.tags, var.public_ip.tags)
    error_message = "An independent reservation must add only one explicitly configured public IP."
  }
}

run "reservation_outputs" {
  command = plan
  variables { public_ip = { name = "pip-example-waf", availability_zones = ["1", "2", "3"], tags = { Purpose = "Reservation", Component = "frontend" } } }
  override_resource {
    target          = azurerm_public_ip.this[0]
    override_during = plan
    values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", ip_address = "203.0.113.10" }
  }
  assert {
    condition     = output.public_ip_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf" && output.public_ip_address == "203.0.113.10"
    error_message = "Stack outputs must expose the exact reserved IP independently of the gateway."
  }
}

run "reserved_gateway_unknown_ids" {
  command = plan
  variables {
    public_ip = { name = "pip-example-waf", availability_zones = ["1", "2", "3"], tags = { Purpose = "Reservation", Component = "frontend" } }
    gateway   = jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration
  }

}

run "reserved_gateway_known_ip" {
  command = plan
  variables {
    public_ip = { name = "pip-example-waf", availability_zones = ["1", "2", "3"], tags = { Purpose = "Reservation", Component = "frontend" } }
    gateway   = jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration
  }
  override_resource {
    target          = azurerm_public_ip.this[0]
    override_during = plan
    values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", ip_address = "203.0.113.10" }
  }
  assert {
    condition     = output.public_ip_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf" && output.public_ip_address == "203.0.113.10"
    error_message = "Stack outputs must expose the exact reserved IP independently of the gateway."
  }
}

run "reject_reservation_empty_name" {
  command = plan
  variables { public_ip = { name = "", availability_zones = ["1"] } }
  expect_failures = [var.public_ip]
}

run "reject_reservation_blank_name" {
  command = plan
  variables { public_ip = { name = " ", availability_zones = ["1"] } }
  expect_failures = [var.public_ip]
}

run "reject_reservation_null_name" {
  command = plan
  variables { public_ip = { name = null, availability_zones = ["1"] } }
  expect_failures = [var.public_ip]
}

run "reject_reservation_invalid_zone" {
  command = plan
  variables { public_ip = { name = "pip-example-waf", availability_zones = ["4"] } }
  expect_failures = [var.public_ip]
}

run "reject_reservation_null_zones" {
  command = plan
  variables { public_ip = { name = "pip-example-waf", availability_zones = null } }
  expect_failures = [var.public_ip]
}

run "reject_reservation_zone_mismatch" {
  command = plan
  variables {
    public_ip = { name = "pip-example-waf", availability_zones = ["1"] }
    gateway   = merge(jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration, { availability_zones = ["1", "2", "3"] })
  }
  expect_failures = [var.public_ip]
}

run "reject_reservation_name_mismatch" {
  command = plan
  variables {
    public_ip = { name = "pip-example-waf", availability_zones = ["1"] }
    gateway   = merge(jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration, { public_ip_name = "pip-conflict" })
  }
  expect_failures = [var.public_ip]
}
