variable "eventgrid_delivery_identity_enabled" {
  description = "Use the system topic's SystemAssigned identity for Event Hub delivery and grant Data Sender first. False preserves legacy delivery."
  type        = bool
  default     = false
  nullable    = false
  validation {
    condition     = !var.eventgrid_delivery_identity_enabled || var.enable_data_explorer
    error_message = "Event Hub identity delivery requires Data Explorer/Event Hub resources."
  }
}
variable "eventgrid_delivery_role_description" {
  description = "Description of the Event Hubs Data Sender role assigned to Event Grid. Preserve the existing description during adoption to avoid replacement caused by description drift."
  type        = string
  default     = "Event Grid sends ingestion notifications using its managed identity."
  nullable    = false
}
variable "eventhub_local_authentication_enabled" {
  description = "Event Hubs local/SAS authentication; null preserves the provider default. Validate identity delivery before disabling existing SAS access."
  type        = bool
  default     = null
  validation {
    condition     = var.eventhub_local_authentication_enabled == false ? var.eventgrid_delivery_identity_enabled : true
    error_message = "Disabling Event Hub SAS authentication requires managed-identity Event Grid delivery."
  }
}
variable "eventhub_public_network_access_enabled" {
  description = "Event Hub namespace public network access; null preserves the historical provider default true."
  type        = bool
  default     = null
}
variable "eventhub_network_rules" {
  description = "Explicit Event Hub rules and trusted services; null leaves the historical block omitted. Public access always matches the namespace setting."
  type = object({
    default_action                 = optional(string, "Allow")
    trusted_service_access_enabled = optional(bool, false)
    ip_rule = optional(list(object({
      ip_mask = string
      action  = optional(string, "Allow")
    })), [])
    virtual_network_rule = optional(set(object({
      subnet_id                                       = string
      ignore_missing_virtual_network_service_endpoint = optional(bool, false)
    })), [])
  })
  default = null
  validation {
    condition = var.eventhub_network_rules == null ? true : (
      contains(["Allow", "Deny"], var.eventhub_network_rules.default_action) &&
      (var.eventhub_network_rules.default_action != "Deny" || length(var.eventhub_network_rules.ip_rule) + length(var.eventhub_network_rules.virtual_network_rule) > 0)
    )
    error_message = "Event Hub default_action must be Allow/Deny; Azure requires IP/VNet rules for Deny. With no rules use Allow and public_network_access_enabled=false."
  }
}

module "eventgrid_sender" {
  source = "../RoleAssignment"
  count  = var.enable_data_explorer && var.eventgrid_delivery_identity_enabled ? 1 : 0

  scope                = azurerm_eventhub.costs_ingestion[0].id
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = azurerm_eventgrid_system_topic.this.identity[0].principal_id
  principal_type       = "ServicePrincipal"
  description          = var.eventgrid_delivery_role_description
}

output "eventgrid_delivery_principal_id" {
  description = "System topic identity used for delivery, or null in legacy mode."
  value       = try(azurerm_eventgrid_system_topic.this.identity[0].principal_id, null)
}
