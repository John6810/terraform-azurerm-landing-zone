# Plan-only fixtures. These tests verify configuration, not tenant permissions,
# category availability, ingestion or a real import plan.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_monitor_aad_diagnostic_setting.this
  override_during = plan
  values = {
    id = "/providers/Microsoft.AADIAM/diagnosticSettings/setByPolicy-LogAnalytics"
  }
}

variables {
  name = "setByPolicy-LogAnalytics"
  # Synthetic category selection, not module defaults. No non-interactive log.
  enabled_log_categories = [
    "AuditLogs",
    "SignInLogs",
    "ServicePrincipalSignInLogs",
    "ManagedIdentitySignInLogs",
    "RiskyUsers",
    "UserRiskEvents",
    "RiskyServicePrincipals",
    "ServicePrincipalRiskEvents",
    "RiskyAgents",
    "AgentRiskEvents",
  ]
  log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-management/providers/Microsoft.OperationalInsights/workspaces/log-example-monitoring"
}

run "law_only_preserves_inventory_and_name" {
  command = plan

  assert {
    condition = (
      azurerm_monitor_aad_diagnostic_setting.this.name == "setByPolicy-LogAnalytics" &&
      azurerm_monitor_aad_diagnostic_setting.this.log_analytics_workspace_id == var.log_analytics_workspace_id &&
      azurerm_monitor_aad_diagnostic_setting.this.storage_account_id == null &&
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_authorization_rule_id == null &&
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_name == null
    )
    error_message = "The existing name and Management destination must be preserved without implicit destinations."
  }
  assert {
    condition = (
      toset([for log in azurerm_monitor_aad_diagnostic_setting.this.enabled_log : log.category]) == var.enabled_log_categories &&
      length(azurerm_monitor_aad_diagnostic_setting.this.enabled_log) == 10
    )
    error_message = "Exactly the ten configured categories, including RiskyAgents and AgentRiskEvents, must reach the resource unchanged."
  }
  assert {
    condition = (
      output.id == "/providers/Microsoft.AADIAM/diagnosticSettings/setByPolicy-LogAnalytics" &&
      output.name == "setByPolicy-LogAnalytics" &&
      output.enabled_log_categories == var.enabled_log_categories &&
      output.destinations.log_analytics_workspace_id == var.log_analytics_workspace_id &&
      output.destinations.storage_account_id == null &&
      output.destinations.eventhub_authorization_rule_id == null &&
      output.destinations.eventhub_name == null
    )
    error_message = "Outputs must expose the tenant ID, unchanged name, categories and nullable configured destinations."
  }
}

run "multiple_destinations_are_preserved_together" {
  command = plan
  variables {
    storage_account_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-archive/providers/Microsoft.Storage/storageAccounts/stentraarchive"
    eventhub_authorization_rule_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-stream/providers/Microsoft.EventHub/namespaces/ehns-entra/authorizationRules/diagnostics"
    eventhub_name                  = "entra-logs"
  }
  assert {
    condition = (
      azurerm_monitor_aad_diagnostic_setting.this.name == var.name &&
      azurerm_monitor_aad_diagnostic_setting.this.log_analytics_workspace_id == var.log_analytics_workspace_id &&
      azurerm_monitor_aad_diagnostic_setting.this.storage_account_id == var.storage_account_id &&
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_authorization_rule_id == var.eventhub_authorization_rule_id &&
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_name == var.eventhub_name &&
      output.enabled_log_categories == var.enabled_log_categories &&
      output.destinations == {
        log_analytics_workspace_id     = var.log_analytics_workspace_id
        storage_account_id             = var.storage_account_id
        eventhub_authorization_rule_id = var.eventhub_authorization_rule_id
        eventhub_name                  = var.eventhub_name
      }
    )
    error_message = "All destinations and categories must coexist on the same diagnostic setting."
  }
}

run "storage_only" {
  command = plan
  variables {
    log_analytics_workspace_id = null
    storage_account_id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-archive/providers/Microsoft.Storage/storageAccounts/stentraarchive"
  }
  assert {
    condition = (
      azurerm_monitor_aad_diagnostic_setting.this.storage_account_id == var.storage_account_id &&
      azurerm_monitor_aad_diagnostic_setting.this.log_analytics_workspace_id == null &&
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_authorization_rule_id == null
    )
    error_message = "Storage must work without a workspace or Event Hub."
  }
}

run "eventhub_rule_without_name" {
  command = plan
  variables {
    log_analytics_workspace_id     = null
    eventhub_authorization_rule_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-stream/providers/Microsoft.EventHub/namespaces/ehns-entra/authorizationRules/diagnostics"
  }
  assert {
    condition = (
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_authorization_rule_id == var.eventhub_authorization_rule_id &&
      azurerm_monitor_aad_diagnostic_setting.this.eventhub_name == null &&
      azurerm_monitor_aad_diagnostic_setting.this.log_analytics_workspace_id == null &&
      azurerm_monitor_aad_diagnostic_setting.this.storage_account_id == null
    )
    error_message = "An Event Hub namespace rule alone must retain Azure's default Event Hub selection."
  }
}

run "categories_have_no_static_allowlist_or_case_normalization" {
  command = plan
  variables {
    enabled_log_categories = ["SignInLogs", "FutureTenantCategory"]
  }
  assert {
    condition     = output.enabled_log_categories == toset(["SignInLogs", "FutureTenantCategory"])
    error_message = "Category names must be transmitted verbatim without a fixed allowlist or implicit additions."
  }
}

run "reject_empty_categories" {
  command = plan
  variables {
    enabled_log_categories = []
  }
  expect_failures = [var.enabled_log_categories]
}

run "reject_empty_category" {
  command = plan
  variables {
    enabled_log_categories = ["AuditLogs", ""]
  }
  expect_failures = [var.enabled_log_categories]
}

run "reject_whitespace_category" {
  command = plan
  variables {
    enabled_log_categories = [" \t "]
  }
  expect_failures = [var.enabled_log_categories]
}

run "reject_null_category" {
  command = plan
  variables {
    enabled_log_categories = ["AuditLogs", null]
  }
  expect_failures = [var.enabled_log_categories]
}

run "reject_missing_destination" {
  command = plan
  variables {
    log_analytics_workspace_id = null
  }
  expect_failures = [azurerm_monitor_aad_diagnostic_setting.this]
}

run "reject_eventhub_name_without_rule_even_with_law" {
  command = plan
  variables {
    eventhub_name = "entra-logs"
  }
  expect_failures = [var.eventhub_name]
}

run "reject_blank_name" {
  command = plan
  variables {
    name = "  "
  }
  expect_failures = [var.name]
}

run "reject_blank_workspace_id" {
  command = plan
  variables {
    log_analytics_workspace_id = " "
  }
  expect_failures = [var.log_analytics_workspace_id]
}

run "reject_wrong_workspace_resource_type" {
  command = plan
  variables {
    log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-archive/providers/Microsoft.Storage/storageAccounts/stentraarchive"
  }
  expect_failures = [var.log_analytics_workspace_id]
}

run "reject_invalid_storage_id" {
  command = plan
  variables {
    storage_account_id = "stentraarchive"
  }
  expect_failures = [var.storage_account_id]
}

run "reject_eventhub_scoped_authorization_rule" {
  command = plan
  variables {
    eventhub_authorization_rule_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-stream/providers/Microsoft.EventHub/namespaces/ehns-entra/eventhubs/entra-logs/authorizationRules/diagnostics"
  }
  expect_failures = [var.eventhub_authorization_rule_id]
}

run "reject_blank_eventhub_name" {
  command = plan
  variables {
    eventhub_authorization_rule_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-stream/providers/Microsoft.EventHub/namespaces/ehns-entra/authorizationRules/diagnostics"
    eventhub_name                  = " "
  }
  expect_failures = [var.eventhub_name]
}
