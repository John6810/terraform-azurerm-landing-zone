output "id" {
  description = "Tenant diagnostic setting ARM ID, usable for declarative import."
  value       = azurerm_monitor_aad_diagnostic_setting.this.id
}

output "name" {
  description = "Explicit diagnostic setting name, unchanged by this module."
  value       = azurerm_monitor_aad_diagnostic_setting.this.name
}

output "enabled_log_categories" {
  description = "Configured diagnostic categories with Azure category casing preserved."
  value       = toset([for log in azurerm_monitor_aad_diagnostic_setting.this.enabled_log : log.category])
}

output "destinations" {
  description = "Configured destination ARM IDs and optional Event Hub name; omitted inputs remain null."
  value = {
    log_analytics_workspace_id     = var.log_analytics_workspace_id
    storage_account_id             = var.storage_account_id
    eventhub_authorization_rule_id = var.eventhub_authorization_rule_id
    eventhub_name                  = var.eventhub_name
  }
}
