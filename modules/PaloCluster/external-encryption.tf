variable "external_disk_encryption_set_id" {
  description = "Existing DES used by every OS disk. Requires enable_disk_encryption = false; the caller owns its vault, key, identity and grants."
  type        = string
  default     = null

  validation {
    condition     = var.external_disk_encryption_set_id == null || !var.enable_disk_encryption
    error_message = "external_disk_encryption_set_id cannot be combined with enable_disk_encryption = true."
  }
  validation {
    condition = var.external_disk_encryption_set_id == null ? true : can(regex(
      "(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/]+/providers/Microsoft\\.Compute/diskEncryptionSets/[^/]+$",
      var.external_disk_encryption_set_id
    )) && trimspace(var.external_disk_encryption_set_id) == var.external_disk_encryption_set_id
    error_message = "external_disk_encryption_set_id must be a DES ARM resource ID."
  }
}

variable "admin_password_key_vault_id" {
  description = "Optional existing vault for the generated initial admin password. Overrides the internal vault only for this secret. The caller supplies private connectivity and deployer permissions; no grants are added for this vault."
  type        = string
  default     = null

  validation {
    condition = var.admin_password_key_vault_id == null ? true : can(regex(
      "(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/]+/providers/Microsoft\\.KeyVault/vaults/[^/]+$",
      var.admin_password_key_vault_id
    )) && trimspace(var.admin_password_key_vault_id) == var.admin_password_key_vault_id
    error_message = "admin_password_key_vault_id must be a Key Vault ARM resource ID."
  }
}

locals {
  effective_disk_encryption_set_id = var.external_disk_encryption_set_id != null ? var.external_disk_encryption_set_id : try(azurerm_disk_encryption_set.this[0].id, null)
}
