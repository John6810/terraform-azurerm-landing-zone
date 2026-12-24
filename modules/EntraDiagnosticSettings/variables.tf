variable "name" {
  description = "Explicit tenant diagnostic setting name. Preserve the existing name when importing; changing it forces replacement."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.name) != ""
    error_message = "name must not be empty or whitespace-only."
  }
}

variable "enabled_log_categories" {
  description = "Explicit, nonempty set of Azure Entra diagnostic categories. Case is preserved; no categories are enabled implicitly or restricted by a static allowlist."
  type        = set(string)
  nullable    = false

  validation {
    condition = length(var.enabled_log_categories) > 0 && alltrue([
      for category in var.enabled_log_categories : try(trimspace(category) != "", false)
    ])
    error_message = "enabled_log_categories must contain at least one category and no null, empty or whitespace-only values."
  }
}

variable "log_analytics_workspace_id" {
  description = "Existing Log Analytics workspace ARM ID, or null. Can coexist with Storage and Event Hub destinations."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.log_analytics_workspace_id == null || can(regex(
      "(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\\s]+/providers/Microsoft\\.OperationalInsights/workspaces/[^/\\s]+$",
      var.log_analytics_workspace_id
    ))
    error_message = "log_analytics_workspace_id must be null or a Log Analytics workspace ARM ID."
  }
}

variable "storage_account_id" {
  description = "Existing Storage account ARM ID, or null. Changing this destination forces replacement in AzureRM 4.80.0."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.storage_account_id == null || can(regex(
      "(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\\s]+/providers/Microsoft\\.Storage/storageAccounts/[^/\\s]+$",
      var.storage_account_id
    ))
    error_message = "storage_account_id must be null or a Storage account ARM ID."
  }
}

variable "eventhub_authorization_rule_id" {
  description = "Existing Event Hub namespace authorization rule ARM ID, or null; event-hub-scoped rules are not supported. Changing it forces replacement in AzureRM 4.80.0."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.eventhub_authorization_rule_id == null || can(regex(
      "(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\\s]+/providers/Microsoft\\.EventHub/namespaces/[^/\\s]+/authorizationRules/[^/\\s]+$",
      var.eventhub_authorization_rule_id
    ))
    error_message = "eventhub_authorization_rule_id must be null or an Event Hub namespace authorization rule ARM ID."
  }
}

variable "eventhub_name" {
  description = "Optional Event Hub name; requires eventhub_authorization_rule_id. Null retains Azure's default Event Hub behavior. Changing it forces replacement in AzureRM 4.80.0."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.eventhub_name == null || can(regex(
      "^[a-zA-Z0-9]([-._a-zA-Z0-9]{0,48}[a-zA-Z0-9])?$", var.eventhub_name
    ))
    error_message = "eventhub_name must be null or 1-50 characters, starting and ending with a letter or digit, with letters, digits, dots, underscores or hyphens inside."
  }

  validation {
    condition     = var.eventhub_name == null || var.eventhub_authorization_rule_id != null
    error_message = "eventhub_name requires eventhub_authorization_rule_id."
  }
}
