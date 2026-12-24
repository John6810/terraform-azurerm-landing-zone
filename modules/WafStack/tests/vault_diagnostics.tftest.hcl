# The vault target is a known synthetic ID so its diagnostic binding can be
# asserted. All infrastructure providers are mocked; no Azure access is used.
mock_provider "azurerm" {
  # Optional+computed destination is unknown when omitted. Model Azure's
  # legacy null response; an explicitly configured Dedicated value still wins.
  mock_resource "azurerm_monitor_diagnostic_setting" {
    override_during = plan
    defaults        = { log_analytics_destination_type = null }
  }
  mock_resource "azurerm_key_vault" {
    override_during = plan
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.KeyVault/vaults/kv-example-waf"
    }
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

run "vault_logs_legacy" {
  command = plan
  variables { diagnostics = merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }) }
  assert {
    condition = (
      length(module.vault_diagnostics.resources) == 1 &&
      keys(module.vault_diagnostics.resources) == ["vault"] &&
      module.vault_diagnostics.resources["vault"].name == "diag-example-waf-vault" &&
      module.vault_diagnostics.resources["vault"].target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.KeyVault/vaults/kv-example-waf" &&
      module.vault_diagnostics.resources["vault"].log_analytics_workspace_id == var.diagnostics.log_analytics_workspace_id &&
      module.vault_diagnostics.resources["vault"].log_analytics_destination_type == null &&
      length(module.vault_diagnostics.resources["vault"].enabled_metric) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_metric).category == "AllMetrics" &&
      length(module.vault_diagnostics.resources["vault"].enabled_log) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category == "AuditEvent" &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category_group == null
    )
    error_message = "Exactly one vault setting must retain its name, target, LAW, AzureDiagnostics destination and AllMetrics, with one category OR one group."
  }
}

run "vault_logs_explicit_null" {
  command = plan
  variables { diagnostics = merge(merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }), { vault_log_category_group = null }) }
  assert {
    condition = (
      length(module.vault_diagnostics.resources) == 1 &&
      keys(module.vault_diagnostics.resources) == ["vault"] &&
      module.vault_diagnostics.resources["vault"].name == "diag-example-waf-vault" &&
      module.vault_diagnostics.resources["vault"].target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.KeyVault/vaults/kv-example-waf" &&
      module.vault_diagnostics.resources["vault"].log_analytics_workspace_id == var.diagnostics.log_analytics_workspace_id &&
      module.vault_diagnostics.resources["vault"].log_analytics_destination_type == null &&
      length(module.vault_diagnostics.resources["vault"].enabled_metric) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_metric).category == "AllMetrics" &&
      length(module.vault_diagnostics.resources["vault"].enabled_log) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category == "AuditEvent" &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category_group == null
    )
    error_message = "Exactly one vault setting must retain its name, target, LAW, AzureDiagnostics destination and AllMetrics, with one category OR one group."
  }
}

run "vault_logs_audit" {
  command = plan
  variables { diagnostics = merge(merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }), { vault_log_category_group = "audit" }) }
  assert {
    condition = (
      length(module.vault_diagnostics.resources) == 1 &&
      keys(module.vault_diagnostics.resources) == ["vault"] &&
      module.vault_diagnostics.resources["vault"].name == "diag-example-waf-vault" &&
      module.vault_diagnostics.resources["vault"].target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.KeyVault/vaults/kv-example-waf" &&
      module.vault_diagnostics.resources["vault"].log_analytics_workspace_id == var.diagnostics.log_analytics_workspace_id &&
      module.vault_diagnostics.resources["vault"].log_analytics_destination_type == null &&
      length(module.vault_diagnostics.resources["vault"].enabled_metric) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_metric).category == "AllMetrics" &&
      length(module.vault_diagnostics.resources["vault"].enabled_log) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category == null &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category_group == "audit"
    )
    error_message = "Exactly one vault setting must retain its name, target, LAW, AzureDiagnostics destination and AllMetrics, with one category OR one group."
  }
}

run "vault_logs_all" {
  command = plan
  variables { diagnostics = merge(merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }), { vault_log_category_group = "allLogs" }) }
  assert {
    condition = (
      length(module.vault_diagnostics.resources) == 1 &&
      keys(module.vault_diagnostics.resources) == ["vault"] &&
      module.vault_diagnostics.resources["vault"].name == "diag-example-waf-vault" &&
      module.vault_diagnostics.resources["vault"].target_resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.KeyVault/vaults/kv-example-waf" &&
      module.vault_diagnostics.resources["vault"].log_analytics_workspace_id == var.diagnostics.log_analytics_workspace_id &&
      module.vault_diagnostics.resources["vault"].log_analytics_destination_type == null &&
      length(module.vault_diagnostics.resources["vault"].enabled_metric) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_metric).category == "AllMetrics" &&
      length(module.vault_diagnostics.resources["vault"].enabled_log) == 1 &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category == null &&
      one(module.vault_diagnostics.resources["vault"].enabled_log).category_group == "allLogs"
    )
    error_message = "Exactly one vault setting must retain its name, target, LAW, AzureDiagnostics destination and AllMetrics, with one category OR one group."
  }
}

run "reject_vault_log_group" {
  command = plan
  variables { diagnostics = merge(merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }), { vault_log_category_group = "AuditEvent" }) }
  expect_failures = [var.diagnostics]
}

run "vault_diagnostics_null" {
  command = plan
  variables { diagnostics = null }
  assert {
    condition     = length(module.vault_diagnostics.resources) == 0 && length(module.vault_diagnostics.ids) == 0
    error_message = "Disabled vault diagnostics must not create a setting, including with a category group selected."
  }
}

run "vault_logs_disabled" {
  command = plan
  variables { diagnostics = merge(merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }), { vault = false, vault_log_category_group = "audit" }) }
  assert {
    condition     = length(module.vault_diagnostics.resources) == 0 && length(module.vault_diagnostics.ids) == 0
    error_message = "Disabled vault diagnostics must not create a setting, including with a category group selected."
  }
}

run "vault_logs_disabled_default" {
  command = plan
  variables { diagnostics = merge(merge(jsondecode(file("tests/fixtures/foundation.json")).diagnostics, { vault_name = "diag-example-waf-vault" }), { vault = false }) }
  assert {
    condition     = length(module.vault_diagnostics.resources) == 0 && length(module.vault_diagnostics.ids) == 0
    error_message = "Disabled vault diagnostics must not create a setting, including with a category group selected."
  }
}

