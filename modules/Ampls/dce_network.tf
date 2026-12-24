# Only networkAcls.publicNetworkAccess is owned here. Azure retains ownership
# of the DCE, its generated endpoints, DCR and every other property.
variable "dce_network_access" {
  description = "Opt-in map of scoped_services key => Enabled/Disabled for existing DCEs. Empty leaves all DCEs unchanged. Restore a value before relinquishing ownership."
  type        = map(string)
  default     = {}
  nullable    = false
  validation {
    condition = alltrue([for key, access in var.dce_network_access :
      contains(["Enabled", "Disabled"], access) &&
      can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Insights/dataCollectionEndpoints/[^/]+$", try(var.scoped_services[key].resource_id, "")))
    ])
    error_message = "dce_network_access must select existing scoped_services DCE keys with Enabled or Disabled values."
  }
}

resource "azapi_update_resource" "dce_network" {
  for_each = { for key, value in var.dce_network_access : key => value if contains(keys(var.scoped_services), key) }

  type        = "Microsoft.Insights/dataCollectionEndpoints@2023-03-11"
  resource_id = var.scoped_services[each.key].resource_id
  body = {
    properties = { networkAcls = { publicNetworkAccess = each.value } }
  }
  depends_on = [azurerm_monitor_private_link_scoped_service.this, module.private_endpoint]
}

output "managed_dce_ids" {
  description = "Existing DCE IDs whose public network property is explicitly managed."
  value       = { for key, patch in azapi_update_resource.dce_network : key => patch.resource_id }
}
