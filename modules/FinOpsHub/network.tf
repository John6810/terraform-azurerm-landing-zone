variable "storage_public_network_access_enabled" {
  description = "Storage public access override; null retains enable_public_access. Trusted-service exceptions are configured separately."
  type        = bool
  default     = null
}
variable "adx_public_network_access_enabled" {
  description = "ADX public access override; null retains enable_public_access."
  type        = bool
  default     = null
}
variable "adf_public_network_access_enabled" {
  description = "ADF public access override; null retains enable_public_access. This does not configure the outbound Azure IR network."
  type        = bool
  default     = null
}
variable "storage_network_rules" {
  description = "Explicit Storage firewall and trusted-service exceptions; null preserves the historical omitted block."
  type = object({
    default_action             = string
    bypass                     = optional(set(string), ["AzureServices"])
    ip_rules                   = optional(set(string), [])
    virtual_network_subnet_ids = optional(set(string), [])
  })
  default = null
  validation {
    condition = var.storage_network_rules == null ? true : contains(["Allow", "Deny"], var.storage_network_rules.default_action) && alltrue([
      for bypass in var.storage_network_rules.bypass : contains(["AzureServices", "Logging", "Metrics", "None"], bypass)
    ])
    error_message = "Storage network rules require Allow/Deny and valid Azure bypass values."
  }
}
variable "blob_delete_retention_days" {
  description = "Deleted Blob retention; null preserves the legacy omitted policy. Separate from export lifecycle cleanup."
  type        = number
  default     = null
  validation {
    condition     = var.blob_delete_retention_days == null ? true : var.blob_delete_retention_days >= 1 && var.blob_delete_retention_days <= 365 && floor(var.blob_delete_retention_days) == var.blob_delete_retention_days
    error_message = "Blob retention must be an integer from 1 to 365, or null."
  }
}
variable "container_delete_retention_days" {
  description = "Deleted Container retention; null preserves the legacy omitted policy."
  type        = number
  default     = null
  validation {
    condition     = var.container_delete_retention_days == null ? true : var.container_delete_retention_days >= 1 && var.container_delete_retention_days <= 365 && floor(var.container_delete_retention_days) == var.container_delete_retention_days
    error_message = "Container retention must be an integer from 1 to 365, or null."
  }
}
variable "adf_managed_virtual_network_enabled" {
  description = "Enable ADF Managed VNet. False preserves the historical configuration."
  type        = bool
  default     = false
  nullable    = false
}
variable "adf_private_runtime_name" {
  description = "Create an Azure IR in the Managed VNet with this name; null creates no IR. Preserve an existing IR name during adoption."
  type        = string
  default     = null
  validation {
    condition     = var.adf_private_runtime_name == null ? true : length(trimspace(var.adf_private_runtime_name)) > 0 && var.adf_managed_virtual_network_enabled && var.adf_existing_integration_runtime_name == null
    error_message = "A private runtime requires Managed VNet and a nonempty name; it cannot be combined with an existing runtime name."
  }
}
variable "adf_existing_integration_runtime_name" {
  description = "Optional caller-managed integration runtime for linked services; mutually exclusive with adf_private_runtime_name."
  type        = string
  default     = null
}
variable "adf_managed_private_endpoints" {
  description = "Stable key => {name, target}; target is adx, storage_blob or storage_dfs. Empty preserves legacy behavior. Approvals are a separate integration step."
  type = map(object({
    name   = string
    target = string
  }))
  default  = {}
  nullable = false
  validation {
    condition = length(var.adf_managed_private_endpoints) == 0 ? true : var.adf_managed_virtual_network_enabled && var.adf_private_runtime_name != null && alltrue([
      for endpoint in var.adf_managed_private_endpoints : length(endpoint.name) > 0 && contains(["adx", "storage_blob", "storage_dfs"], endpoint.target) && (endpoint.target != "adx" || var.enable_data_explorer)
    ])
    error_message = "Managed endpoints require Managed VNet/private IR; targets must be storage_blob/storage_dfs, or adx with Data Explorer enabled."
  }
  validation {
    condition     = length(distinct([for endpoint in var.adf_managed_private_endpoints : endpoint.name])) == length(var.adf_managed_private_endpoints)
    error_message = "Managed private endpoint names must be unique."
  }
}

resource "azurerm_data_factory_integration_runtime_azure" "private" {
  count                   = var.adf_private_runtime_name != null ? 1 : 0
  name                    = var.adf_private_runtime_name
  data_factory_id         = azurerm_data_factory.this.id
  location                = var.location
  virtual_network_enabled = true
}

locals {
  adf_runtime_name = var.adf_private_runtime_name != null ? azurerm_data_factory_integration_runtime_azure.private[0].name : var.adf_existing_integration_runtime_name
  adf_endpoint_targets = {
    adx          = { id = try(azurerm_kusto_cluster.this[0].id, null), group = "cluster", type = "kusto" }
    storage_blob = { id = azurerm_storage_account.this.id, group = "blob", type = "storage" }
    storage_dfs  = { id = azurerm_storage_account.this.id, group = "dfs", type = "storage" }
  }
}

resource "azurerm_data_factory_managed_private_endpoint" "outbound" {
  for_each           = var.adf_managed_private_endpoints
  name               = each.value.name
  data_factory_id    = azurerm_data_factory.this.id
  target_resource_id = try(local.adf_endpoint_targets[each.value.target].id, null)
  subresource_name   = try(local.adf_endpoint_targets[each.value.target].group, null)
  depends_on         = [azurerm_data_factory_integration_runtime_azure.private]
}

output "adf_private_endpoint_approval_requests" {
  description = "Exact MPE/target IDs for PrivateEndpointApprovals.connections; physical PE IDs are resolved from ADF by that integration."
  value = { for key, endpoint in azurerm_data_factory_managed_private_endpoint.outbound : key => {
    selector                        = "adf"
    adf_managed_private_endpoint_id = endpoint.id
    target_resource_id              = endpoint.target_resource_id
    target_type                     = local.adf_endpoint_targets[var.adf_managed_private_endpoints[key].target].type
  } }
}
output "adf_integration_runtime_name" {
  description = "Runtime used by Storage/ADX linked services, or null for the default Azure IR."
  value       = local.adf_runtime_name
}
