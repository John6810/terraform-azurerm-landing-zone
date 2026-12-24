variable "managed_hsm_id" {
  type        = string
  nullable    = false
  description = "ARM resource ID of the existing, activated Managed HSM. Preserve its exact casing when migrating UUIDv5-named assignments."

  validation {
    condition     = can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft.KeyVault/managedHSMs/[^/]+$", var.managed_hsm_id))
    error_message = "managed_hsm_id must be an ARM Managed HSM resource ID."
  }
}

variable "role_assignments" {
  type = map(object({
    principal_id         = string
    scope                = optional(string, "/keys") # "/" | "/keys" | "/keys/<key-name>"
    role_definition_name = optional(string)          # built-in role name (see below)
    role_definition_id   = optional(string)          # OR explicit role definition resource id (custom roles)
    name                 = optional(string)          # GUID; auto-generated (uuidv5) when null
  }))
  default     = {}
  nullable    = false
  description = <<-EOT
    Managed HSM LOCAL RBAC (data-plane) role assignments, keyed by an arbitrary
    stable key. Each entry sets EXACTLY ONE of role_definition_name (built-in)
    or role_definition_id (custom). Built-in role names:
      Managed HSM Administrator | Managed HSM Crypto Officer |
      Managed HSM Crypto User | Managed HSM Policy Administrator |
      Managed HSM Crypto Auditor | Managed HSM Crypto Service Encryption User |
      Managed HSM Crypto Service Release User | Managed HSM Backup | Managed HSM Restore
    scope: "/" (HSM-wide), "/keys" (all keys, default), or "/keys/<key-name>".
    REQUIRES the HSM to be activated (security domain) — typically a second apply.
  EOT

  validation {
    condition = alltrue([
      for r in var.role_assignments :
      (r.role_definition_name != null) != (r.role_definition_id != null)
    ])
    error_message = "Each role_assignments entry must set EXACTLY ONE of role_definition_name or role_definition_id."
  }

  validation {
    condition = alltrue([
      for r in var.role_assignments :
      r.role_definition_name == null || contains([
        "Managed HSM Administrator", "Managed HSM Crypto Officer", "Managed HSM Crypto User",
        "Managed HSM Policy Administrator", "Managed HSM Crypto Auditor",
        "Managed HSM Crypto Service Encryption User", "Managed HSM Crypto Service Release User",
        "Managed HSM Backup", "Managed HSM Restore",
      ], r.role_definition_name)
    ])
    error_message = "role_definition_name must be a Managed HSM built-in role (see variable description)."
  }

  validation {
    condition = alltrue([
      for r in var.role_assignments :
      r.scope == "/" || can(regex("^/keys(/[^/]+)?$", r.scope))
    ])
    error_message = "scope must be '/', '/keys', or '/keys/<key-name>'."
  }
}
