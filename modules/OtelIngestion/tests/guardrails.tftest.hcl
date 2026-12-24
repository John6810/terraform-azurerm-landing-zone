mock_provider "azurerm" {}
mock_provider "azapi" {}

override_resource {
  target = azurerm_log_analytics_workspace.logs
  values = {
    id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test/providers/Microsoft.OperationalInsights/workspaces/log-test"
  }
}
override_resource {
  target = azurerm_application_insights.application
  values = {
    id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test/providers/Microsoft.Insights/components/appi-test"
  }
}
override_resource {
  target          = azurerm_user_assigned_identity.collector
  override_during = plan
  values = {
    id           = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/test"
    client_id    = "22222222-2222-2222-2222-222222222222"
    principal_id = "33333333-3333-3333-3333-333333333333"
  }
}
override_resource {
  target = azapi_resource.endpoint
  values = {
    id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test/providers/Microsoft.Insights/dataCollectionEndpoints/dce-test"
    output = { properties = {
      logsIngestion    = { endpoint = "https://logs.example.invalid" }
      metricsIngestion = { endpoint = "https://metrics.example.invalid" }
    } }
  }
}
override_resource {
  target          = azapi_resource.rule
  override_during = plan
  values = {
    id     = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test/providers/Microsoft.Insights/dataCollectionRules/test"
    output = { properties = { immutableId = "dcr-test" } }
  }
}

variables {
  name_suffix                = "svc-prod-gwc-test"
  location                   = "germanywestcentral"
  resource_group_name        = "test"
  resource_group_id          = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test"
  azure_monitor_workspace_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/test/providers/Microsoft.Monitor/accounts/test"
  oidc_issuer_url            = "https://issuer.example.invalid/"
  namespace                  = "sample-prod"
}

run "private_direct_ingestion" {
  command = plan
  assert {
    condition     = azurerm_role_assignment.publisher.scope == azapi_resource.rule.id && azurerm_role_assignment.publisher.role_definition_name == "Monitoring Metrics Publisher"
    error_message = "Collector access must remain scoped to publishing on its DCR."
  }
  assert {
    condition = (
      azurerm_log_analytics_workspace.logs.internet_ingestion_access_type == "Disabled" &&
      azurerm_log_analytics_workspace.logs.internet_query_access_type == "Disabled" &&
      !azurerm_application_insights.application.internet_ingestion_enabled &&
      !azurerm_application_insights.application.internet_query_enabled
    )
    error_message = "Public ingestion and public queries must be disabled on both Log Analytics and Application Insights."
  }
  assert {
    condition     = azurerm_log_analytics_workspace.logs.daily_quota_gb == 0.1 && !azurerm_application_insights.application.local_authentication_enabled
    error_message = "Preserve the workspace daily cap and disable key-based authentication on Application Insights."
  }
  assert {
    condition     = azurerm_federated_identity_credential.collector.user_assigned_identity_id == azurerm_user_assigned_identity.collector.id
    error_message = "The federated credential must belong to the collector's managed identity."
  }
  assert {
    condition     = azapi_resource.endpoint.body.properties.networkAcls.publicNetworkAccess == "Disabled"
    error_message = "OTLP ingestion must not expose a public ingestion endpoint."
  }
  assert {
    condition     = !can(azapi_resource.rule.body.properties.dataSources)
    error_message = "Do not silently enable the AKS/AMA preview data sources."
  }
  assert {
    condition     = length(azapi_resource.rule.body.properties.dataFlows) == 2
    error_message = "Logs/traces and metrics must keep separate destinations."
  }
}

run "reject_unlimited_cost" {
  command = plan
  variables { daily_quota_gb = -1 }
  expect_failures = [var.daily_quota_gb]
}
