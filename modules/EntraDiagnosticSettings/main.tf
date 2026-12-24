# Tenant scope: /providers/Microsoft.aadiam, independent of the provider's
# subscription. Authentication and existing destinations belong to the caller.
resource "azurerm_monitor_aad_diagnostic_setting" "this" {
  name                           = var.name
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  storage_account_id             = var.storage_account_id
  eventhub_authorization_rule_id = var.eventhub_authorization_rule_id
  eventhub_name                  = var.eventhub_name

  dynamic "enabled_log" {
    for_each = var.enabled_log_categories
    content {
      category = enabled_log.value
    }
  }

  lifecycle {
    precondition {
      condition = (
        var.log_analytics_workspace_id != null ||
        var.storage_account_id != null ||
        var.eventhub_authorization_rule_id != null
      )
      error_message = "At least one destination must be supplied: log_analytics_workspace_id, storage_account_id or eventhub_authorization_rule_id."
    }
  }
}
