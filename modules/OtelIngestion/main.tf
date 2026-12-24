# Native OTLP ingestion using the Microsoft-documented DCE/DCR path.
# AMPLS links belong to the existing central scope owner, outside this module.
resource "azurerm_log_analytics_workspace" "logs" {
  name                           = "log-${var.name_suffix}"
  location                       = var.location
  resource_group_name            = var.resource_group_name
  retention_in_days              = 30
  daily_quota_gb                 = var.daily_quota_gb
  sku                            = "PerGB2018"
  local_authentication_enabled   = false
  internet_ingestion_access_type = "Disabled"
  internet_query_access_type     = "Disabled"
  tags                           = var.tags
}

resource "azurerm_application_insights" "application" {
  name                         = "appi-${var.name_suffix}"
  location                     = var.location
  resource_group_name          = var.resource_group_name
  workspace_id                 = azurerm_log_analytics_workspace.logs.id
  application_type             = "web"
  retention_in_days            = 30
  local_authentication_enabled = false
  internet_ingestion_enabled   = false
  internet_query_enabled       = false
  tags                         = var.tags
}

resource "azapi_resource" "endpoint" {
  type      = "Microsoft.Insights/dataCollectionEndpoints@2024-03-11"
  parent_id = var.resource_group_id
  name      = "dce-${var.name_suffix}"
  location  = var.location
  tags      = var.tags
  body = {
    properties = {
      networkAcls = { publicNetworkAccess = "Disabled" }
    }
  }
  response_export_values = ["properties.logsIngestion.endpoint", "properties.metricsIngestion.endpoint"]
}

resource "azapi_resource" "rule" {
  type      = "Microsoft.Insights/dataCollectionRules@2024-03-11"
  parent_id = var.resource_group_id
  name      = "dcr-${var.name_suffix}"
  location  = var.location
  tags      = var.tags
  body = {
    properties = {
      description              = "Native OTLP from the dedicated workload-identity collector"
      dataCollectionEndpointId = azapi_resource.endpoint.id
      references = {
        applicationInsights = [{ name = "application", resourceId = azurerm_application_insights.application.id }]
      }
      # Only direct OTLP ingestion; no AKS/AMA preview add-on or host association.
      directDataSources = {
        otelLogs = [{
          name                           = "logs"
          streams                        = ["Microsoft-OTel-Logs"]
          enrichWithResourceAttributes   = ["*"]
          enrichWithReference            = "application"
          replaceResourceIdWithReference = true
        }]
        otelTraces = [{
          name                           = "traces"
          streams                        = ["Microsoft-OTel-Traces-Spans", "Microsoft-OTel-Traces-Events", "Microsoft-OTel-Traces-Resources"]
          enrichWithResourceAttributes   = ["*"]
          enrichWithReference            = "application"
          replaceResourceIdWithReference = true
        }]
        otelMetrics = [{
          name                         = "metrics"
          streams                      = ["Custom-Metrics-Otel"]
          enrichWithResourceAttributes = ["*"]
          enrichWithReference          = "application"
        }]
      }
      destinations = {
        logAnalytics       = [{ name = "logs", workspaceResourceId = azurerm_log_analytics_workspace.logs.id }]
        monitoringAccounts = [{ name = "metrics", accountResourceId = var.azure_monitor_workspace_id }]
      }
      dataFlows = [
        { streams = ["Microsoft-OTel-Logs", "Microsoft-OTel-Traces-Spans", "Microsoft-OTel-Traces-Events", "Microsoft-OTel-Traces-Resources"], destinations = ["logs"] },
        { streams = ["Custom-Metrics-Otel"], destinations = ["metrics"] }
      ]
    }
  }
  response_export_values = ["properties.immutableId"]
}

resource "azurerm_user_assigned_identity" "collector" {
  name                = "id-${var.name_suffix}-otel"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_federated_identity_credential" "collector" {
  name                      = "fic-${var.namespace}-otel"
  user_assigned_identity_id = azurerm_user_assigned_identity.collector.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.oidc_issuer_url
  subject                   = "system:serviceaccount:${var.namespace}:${var.service_account_name}"
}

resource "azurerm_role_assignment" "publisher" {
  scope                = azapi_resource.rule.id
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = azurerm_user_assigned_identity.collector.principal_id
  principal_type       = "ServicePrincipal"
}
