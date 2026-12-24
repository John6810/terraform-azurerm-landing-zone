variable "subscription_id" {
  description = "Explicit subscription UUID owning these feature registrations."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id must be a UUID without an ARM path, braces or whitespace."
  }
}

variable "features" {
  description = "Explicit registrations keyed by stable, plan-known map keys. Empty by default; no resource provider is registered or managed by this module. Configure the caller's AzAPI provider with skip_provider_registration=true."
  type = map(object({
    provider_namespace = string
    feature_name       = string
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in keys(var.features) : can(regex("^[A-Za-z0-9][A-Za-z0-9_-]*$", key))])
    error_message = "Feature map keys must be nonempty, stable identifiers using letters, digits, underscores or hyphens."
  }
  validation {
    condition = alltrue([for feature in var.features : try(
      can(regex("^[A-Za-z][A-Za-z0-9]*(\\.[A-Za-z][A-Za-z0-9]*)+$", feature.provider_namespace)) &&
      can(regex("^[A-Za-z0-9][A-Za-z0-9._-]*$", feature.feature_name)), false
    )])
    error_message = "Each feature requires a dotted provider namespace and a nonempty feature name containing only letters, digits, periods, underscores or hyphens; nulls and ARM paths are invalid."
  }
  validation {
    condition = try(length(distinct([
      for feature in var.features : lower("${feature.provider_namespace}/${feature.feature_name}")
    ])) == length(var.features), false)
    error_message = "A namespace/feature pair must have only one owner in the map, ignoring case."
  }
}
