variable "managed_hsm_id" {
  type        = string
  nullable    = false
  description = "ARM resource ID of the existing, activated Managed HSM. Passed through with its original casing; not a data-plane URI."

  # Keep the same ID contract as ../ManagedHsmRoleAssignments.
  validation {
    condition     = can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft.KeyVault/managedHSMs/[^/]+$", var.managed_hsm_id))
    error_message = "managed_hsm_id must be an ARM Managed HSM resource ID."
  }
}

variable "keys" {
  description = "RSA-HSM keys indexed by stable Terraform map keys. Explicit Azure names must be distinct ignoring case. Expiration is caller-owned UTC RFC 3339 at whole-second precision (YYYY-MM-DDTHH:MM:SSZ)."
  type = map(object({
    name            = string
    key_size        = number
    key_opts        = set(string)
    expiration_date = string
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in var.keys : can(regex("^[0-9A-Za-z-]{1,127}$", key.name))])
    error_message = "Each key name must contain 1-127 letters, digits or hyphens. Names must not be null, empty or contain spaces."
  }

  validation {
    condition     = try(length(distinct([for key in var.keys : lower(key.name)])) == length(var.keys), false)
    error_message = "Azure key names must be unique within keys, ignoring case."
  }

  validation {
    condition     = alltrue([for key in var.keys : try(contains([2048, 3072], key.key_size), false)])
    error_message = "key_size must be 2048 or 3072 bits for this Power Platform RSA-HSM contract."
  }

  validation {
    condition = alltrue([for key in var.keys : try(
      length(key.key_opts) > 0 && alltrue([for operation in key.key_opts : contains([
        "decrypt", "encrypt", "sign", "unwrapKey", "verify", "wrapKey", "import"
      ], operation)]), false
    )])
    error_message = "key_opts must be a nonempty set of case-sensitive AzureRM operations: decrypt, encrypt, sign, unwrapKey, verify, wrapKey or import. Null elements are invalid."
  }

  validation {
    condition = alltrue([for key in var.keys :
      can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", key.expiration_date)) &&
      can(timeadd(key.expiration_date, "0s"))
    ])
    error_message = "expiration_date must be a real UTC RFC 3339 timestamp at whole-second precision: YYYY-MM-DDTHH:MM:SSZ. Null, offsets and fractional seconds are not accepted."
  }
}
