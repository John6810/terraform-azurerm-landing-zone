variable "serialize_operations" {
  description = "Serialize approval and Grafana refresh operations with AzAPI locks. Set false to omit locks (null) when adopting existing tracked operations. Null and [] are not interchangeable; changing locks can replay Azure requests."
  type        = bool
  default     = true
  nullable    = false
}

variable "connections" {
  description = "Explicit approval requests keyed by stable caller keys. Select exactly one: physical PE ID, ADF MPE ID (reads resourceId), or strict Grafana match. No wildcard approvals."
  type = map(object({
    selector                        = string
    target_resource_id              = string
    target_type                     = string
    physical_private_endpoint_id    = optional(string)
    adf_managed_private_endpoint_id = optional(string)
    description                     = optional(string, "Approved by Terraform")
    grafana = optional(object({
      resource_id            = string
      physical_endpoint_name = string
      group_id               = string
      request_message        = string
      refresh_after_approval = optional(bool, false)
    }))
  }))
  default  = {}
  nullable = false
  validation {
    condition = alltrue([for request in var.connections :
      (request.target_type == "storage" ? can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Storage/storageAccounts/[^/]+$", request.target_resource_id)) :
      request.target_type == "kusto" ? can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Kusto/clusters/[^/]+$", request.target_resource_id)) : false) &&
      length(compact([request.physical_private_endpoint_id, request.adf_managed_private_endpoint_id, request.grafana == null ? null : "grafana"])) == 1 &&
      (request.selector == "physical" ? request.physical_private_endpoint_id != null : request.selector == "adf" ? request.adf_managed_private_endpoint_id != null : request.selector == "grafana" ? request.grafana != null : false)
    ])
    error_message = "Each request must target a matching storage/kusto ARM ID and specify selector physical/adf/grafana with exactly its corresponding selector fields."
  }
  validation {
    condition = alltrue([for request in var.connections :
      (request.physical_private_endpoint_id == null ? true : can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Network/privateEndpoints/[^/]+$", request.physical_private_endpoint_id))) &&
      (request.adf_managed_private_endpoint_id == null ? true : can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.DataFactory/factories/[^/]+/managedVirtualNetworks/[^/]+/managedPrivateEndpoints/[^/]+$", request.adf_managed_private_endpoint_id))) &&
      (request.grafana == null ? true : request.target_type == "kusto" && request.grafana.group_id == "cluster" &&
        length(request.grafana.physical_endpoint_name) > 0 && length(request.grafana.request_message) > 0 &&
      can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Dashboard/grafana/[^/]+$", request.grafana.resource_id)))
    ])
    error_message = "Selectors require valid ARM IDs. Grafana requires an exact physical PE name, nonempty correlation message and a Kusto cluster target."
  }
}
