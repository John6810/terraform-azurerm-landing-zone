###############################################################
# MODULE: PrivateDnsZones - Variables
###############################################################

###############################################################
# REQUIRED VARIABLES
###############################################################
variable "location" {
  type        = string
  description = "Azure region"
  nullable    = false
}

variable "resource_group_name" {
  type        = string
  nullable    = false
  description = "Existing resource group name (caller-provided). PrivateDnsZones v0.2.9 no longer creates the RG — caller must supply an existing one (typically via ../ResourceGroup in their root module)."
}

variable "resource_group_id" {
  type        = string
  nullable    = false
  description = "Existing resource group resource ID (caller-provided). Wired as `parent_id` to the AVM ptn module. Caller usually obtains this from their ../ResourceGroup module call (e.g. `module.dns_rg.id`)."
}

###############################################################
# OPTIONAL VARIABLES
###############################################################
variable "virtual_network_links" {
  type = map(object({
    virtual_network_resource_id = string
    resolution_policy           = optional(string)
  }))
  default     = {}
  nullable    = false
  description = <<-EOT
  VNets to link to all DNS zones. Key = logical name, value.virtual_network_resource_id = VNet resource ID.

  resolution_policy (optional): "Default" | "NxDomainRedirect". NxDomainRedirect = "fallback to
  internet" on the VNet link — when an authoritative NXDOMAIN is returned for a private-link zone,
  the Azure recursive resolver retries public recursion. The AVM module only applies a non-Default
  policy to zones that actually support Private Link; zones that don't support it silently ignore
  it, so a blanket NxDomainRedirect is safe. Requires Microsoft.Network API 2024-06-01+ (the AVM
  module already targets a compatible version).
  EOT

  validation {
    condition = alltrue([
      for l in values(var.virtual_network_links) :
      l.resolution_policy == null || contains(["Default", "NxDomainRedirect"], l.resolution_policy)
    ])
    error_message = "Each virtual_network_links[*].resolution_policy must be null, \"Default\", or \"NxDomainRedirect\"."
  }
}

variable "additional_virtual_network_links" {
  description = "Additional links to existing AVM zone keys only: zone key => link key => VNet ID and optional resolution_policy (Default or NxDomainRedirect). Keys are stable even when IDs are unknown. Existing default links cannot be overridden."
  type = map(map(object({
    virtual_network_resource_id = string
    resolution_policy           = optional(string, "Default")
  })))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for zone_key in keys(var.additional_virtual_network_links) :
      contains(keys(module.private_dns_zones.private_dns_zone_resource_ids), zone_key)
    ])
    error_message = "additional_virtual_network_links zone keys must exist in private_dns_zone_resource_ids; this input never creates zones."
  }

  validation {
    condition = try(alltrue(flatten([
      for zone_key, links in var.additional_virtual_network_links : [
        for link_key, link in links :
        can(regex("^[A-Za-z0-9_-]+$", link_key)) &&
        can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft[.]Network/virtualNetworks/[^/]+$", link.virtual_network_resource_id)) &&
        contains(["Default", "NxDomainRedirect"], link.resolution_policy)
      ]
    ])), false)
    error_message = "Each additional link must be non-null, have a nonempty alphanumeric/underscore/hyphen key, a valid VNet resource ID, and resolution_policy Default or NxDomainRedirect. Zone link maps must not be null."
  }

  validation {
    condition = try(alltrue([
      for links in values(var.additional_virtual_network_links) :
      length(distinct([for k in concat(keys(var.virtual_network_links), keys(links)) : lower(k)])) == length(var.virtual_network_links) + length(links) &&
      length(distinct(concat(
        [for link in values(var.virtual_network_links) : lower(link.virtual_network_resource_id)],
        [for link in values(links) : lower(link.virtual_network_resource_id)]
      ))) == length(var.virtual_network_links) + length(links)
    ]), false)
    error_message = "Additional link keys and VNet IDs must be distinct within each zone (case-insensitive), including existing default links; overriding a default link is not allowed."
  }
}

variable "lock" {
  type = object({
    kind = string
    name = optional(string)
  })
  default     = null
  description = "Optional management lock on the hosting resource group (passes through to the AVM ptn module). Standard house shape — kind in {CanNotDelete, ReadOnly}."

  validation {
    condition     = var.lock == null || contains(["CanNotDelete", "ReadOnly"], try(var.lock.kind, ""))
    error_message = "lock.kind must be CanNotDelete or ReadOnly when lock is set."
  }
}

variable "tags" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Tags"
}
