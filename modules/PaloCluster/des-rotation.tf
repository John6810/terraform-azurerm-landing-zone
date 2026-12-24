# Keep the historical policy and time_offset path unless explicitly configured.
variable "disk_encryption_key_rotation_policy" {
  description = "Optional DES-key rotation policy. Null retains P2Y validity, P30D notification and P30D before-expiry rotation. A custom policy requires the existing-key expiration adoption contract. Durations are positive whole D/M/Y ISO 8601 periods; choose exactly one rotation trigger."
  type = object({
    expire_after         = string
    notify_before_expiry = string
    time_after_creation  = optional(string)
    time_before_expiry   = optional(string)
  })
  default = null

  validation {
    condition = var.disk_encryption_key_rotation_policy == null ? true : alltrue([
      for duration in values(var.disk_encryption_key_rotation_policy) :
      duration == null ? true : can(regex("^P[1-9][0-9]*[DMY]$", duration))
    ]) && var.disk_encryption_key_rotation_policy.expire_after != null && var.disk_encryption_key_rotation_policy.notify_before_expiry != null
    error_message = "Rotation validity and notification are required; all supplied durations must be positive whole periods such as P30D, P6M or P2Y."
  }

  validation {
    condition = var.disk_encryption_key_rotation_policy == null ? true : (
      (var.disk_encryption_key_rotation_policy.time_after_creation != null ? 1 : 0) +
      (var.disk_encryption_key_rotation_policy.time_before_expiry != null ? 1 : 0) == 1
    )
    error_message = "Choose exactly one of time_after_creation or time_before_expiry."
  }

  validation {
    condition     = var.disk_encryption_key_rotation_policy == null || !var.enable_disk_encryption || var.disk_encryption_key_expiration_adoption != null
    error_message = "A custom DES rotation policy requires disk_encryption_key_expiration_adoption for the existing key, so later versions cannot inherit the frozen legacy expiration date."
  }
}

variable "disk_encryption_key_expiration_adoption" {
  description = "Opt-in contract for an EXISTING DES key: its current 32-character version and an explicitly approved future UTC expiration_date. Only that version uses this date; subsequent versions retain their observed Azure expiry. Keep this object configured after rotation. Null preserves the legacy frozen time_offset behavior."
  type = object({
    version         = string
    expiration_date = string
  })
  default = null

  validation {
    condition     = var.disk_encryption_key_expiration_adoption == null ? true : can(regex("^[0-9a-fA-F]{32}$", var.disk_encryption_key_expiration_adoption.version))
    error_message = "Expiration adoption requires the existing key's exact 32-character hexadecimal version."
  }

  validation {
    condition = var.disk_encryption_key_expiration_adoption == null ? true : (
      can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", var.disk_encryption_key_expiration_adoption.expiration_date)) &&
      can(timecmp(var.disk_encryption_key_expiration_adoption.expiration_date, var.disk_encryption_key_expiration_adoption.expiration_date))
    )
    error_message = "Expiration adoption requires an explicit UTC RFC3339 date with seconds (YYYY-MM-DDTHH:MM:SSZ)."
  }
}

locals {
  des_rotation_policy = var.disk_encryption_key_rotation_policy == null ? {
    expire_after         = "P2Y"
    notify_before_expiry = "P30D"
    time_after_creation  = null
    time_before_expiry   = "P30D"
  } : var.disk_encryption_key_rotation_policy

  # Conservative bounds avoid treating calendar months/years as fixed days.
  des_rotation_days = {
    for key, value in local.des_rotation_policy : key => {
      min = try(tonumber(regex("^P([1-9][0-9]*)([DMY])$", value)[0]) * { D = 1, M = 28, Y = 365 }[regex("^P([1-9][0-9]*)([DMY])$", value)[1]], 0)
      max = try(tonumber(regex("^P([1-9][0-9]*)([DMY])$", value)[0]) * { D = 1, M = 31, Y = 366 }[regex("^P([1-9][0-9]*)([DMY])$", value)[1]], 0)
    }
  }

  des_expiration_adoption_enabled = var.enable_disk_encryption && var.disk_encryption_key_expiration_adoption != null
  des_observed_key_version        = try(lower(regex("/([0-9a-fA-F]{32})$", data.azapi_resource.des_key_metadata[0].output.properties.keyUriWithVersion)[0]), null)
  des_observed_key_expiration     = try(timeadd("1970-01-01T00:00:00Z", "${data.azapi_resource.des_key_metadata[0].output.properties.attributes.exp}s"), null)
  des_adoption_version_is_current = local.des_expiration_adoption_enabled ? local.des_observed_key_version == try(lower(var.disk_encryption_key_expiration_adoption.version), "invalid") : false
  # The fallback keeps a syntactically valid non-null provider argument while
  # the lifecycle guard rejects missing/invalid metadata. It can never apply.
  des_key_expiration_date = local.des_expiration_adoption_enabled ? (
    local.des_adoption_version_is_current ? var.disk_encryption_key_expiration_adoption.expiration_date : try(coalesce(local.des_observed_key_expiration, var.disk_encryption_key_expiration_adoption.expiration_date), null)
  ) : try(time_offset.des_key_expiry[0].rfc3339, null)
}

# ARM GET returns current-version metadata. AzureRM's key data source exposes
# version but not expiration; this read does not write keys or rotation policy.
data "azapi_resource" "des_key_metadata" {
  count = local.des_expiration_adoption_enabled ? 1 : 0

  type = "Microsoft.KeyVault/vaults/keys@2024-11-01"
  # This mode is only for an existing key. Derive its known ARM ID from the
  # same subscription/name inputs, so a vault update cannot defer this read.
  resource_id            = "${data.azurerm_subscription.current.id}/resourceGroups/${var.resource_group_name}/providers/Microsoft.KeyVault/vaults/${local.kv_name}/keys/key-${var.workload}-disk-encryption"
  response_export_values = ["properties.keyUriWithVersion", "properties.attributes"]
}
