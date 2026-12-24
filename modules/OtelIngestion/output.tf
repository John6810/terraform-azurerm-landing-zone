output "workspace_id" {
  value       = azurerm_log_analytics_workspace.logs.id
  description = "Dedicated capped logs/traces workspace; attach to the existing AMPLS."
}
output "application_insights_id" {
  value       = azurerm_application_insights.application.id
  description = "Application Insights experience resource; attach to the existing AMPLS."
}
output "data_collection_endpoint_id" {
  value       = azapi_resource.endpoint.id
  description = "Attach this DCE to the existing AMPLS before ingestion."
}
output "data_collection_rule_id" {
  value       = azapi_resource.rule.id
  description = "DCR on which the collector identity has Metrics Publisher."
}
output "collector_client_id" {
  value       = azurerm_user_assigned_identity.collector.client_id
  description = "Client ID for the dedicated collector ServiceAccount annotation."
}
output "collector_principal_id" {
  value       = azurerm_user_assigned_identity.collector.principal_id
  description = "Object ID for auditing the telemetry-only grant."
}
output "otlp_endpoints" {
  description = "OTLP/HTTP URLs for the collector; public hostnames must resolve privately."
  value = {
    logs    = "${azapi_resource.endpoint.output.properties.logsIngestion.endpoint}/datacollectionRules/${azapi_resource.rule.output.properties.immutableId}/streams/Microsoft-OTLP-Logs/otlp/v1/logs"
    traces  = "${azapi_resource.endpoint.output.properties.logsIngestion.endpoint}/datacollectionRules/${azapi_resource.rule.output.properties.immutableId}/streams/Microsoft-OTLP-Traces/otlp/v1/traces"
    metrics = "${azapi_resource.endpoint.output.properties.metricsIngestion.endpoint}/datacollectionRules/${azapi_resource.rule.output.properties.immutableId}/streams/Custom-Metrics-Otel/otlp/v1/metrics"
  }
}
