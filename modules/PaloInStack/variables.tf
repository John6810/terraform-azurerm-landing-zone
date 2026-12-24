variable "subscription_acronym" {
  type        = string
  nullable    = false
  description = "Naming acronym forwarded unchanged to the child modules."
}
variable "environment" {
  type        = string
  nullable    = false
  description = "Environment naming segment."
}
variable "region_code" {
  type        = string
  nullable    = false
  description = "Region naming segment."
}
variable "location" {
  type        = string
  nullable    = false
  description = "Common Azure region for the vault, PE, DES and appliances."
}
variable "resource_group_name" {
  type        = string
  nullable    = false
  description = "Existing caller-owned resource group; the stack creates no RG."
}
variable "tenant_id" {
  type        = string
  default     = null
  description = "Vault tenant; null retains KeyVaultStack's provider-based detection."
}
variable "tags" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Common tags, merged with per-component tags. Existing child time resources still own CreatedOn."
}
variable "vault" {
  description = "Private KeyVaultStack configuration. An explicit name makes the vault ARM ID known during a fresh plan. PE naming uses workload/kv_suffix and the common naming segments."
  type = object({
    name                             = string
    workload                         = optional(string, "in")
    kv_suffix                        = optional(string)
    sku_name                         = optional(string, "standard")
    subnet_id                        = string
    private_dns_zone_ids             = list(string)
    pe_private_ip_address            = optional(string)
    pe_custom_network_interface_name = optional(string)
    soft_delete_retention_days       = optional(number, 90)
    network_acls = optional(object({
      default_action = string
      bypass         = string
      ip_rules       = optional(list(string), [])
      subnet_ids     = optional(list(string), [])
    }), { default_action = "Deny", bypass = "AzureServices" })
    tags = optional(map(string), {})
  })
  nullable = false
  validation {
    condition     = try(trimspace(var.vault.name) != "" && length(var.vault.private_dns_zone_ids) > 0, false)
    error_message = "Supply an explicit vault name and at least one existing private DNS zone ID."
  }
  validation {
    condition     = var.vault.network_acls.default_action == "Deny" && var.vault.network_acls.bypass == "AzureServices"
    error_message = "The private DES vault must retain Deny ACLs and the AzureServices trusted-service bypass."
  }
}
variable "deployer_object_id" {
  type        = string
  nullable    = false
  description = "Object ID of the deploying service principal. Only vault-scoped Crypto Officer and Secrets Officer grants are created."
  validation {
    condition     = can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.deployer_object_id))
    error_message = "deployer_object_id must be a service principal object-ID GUID."
  }
}
variable "access_descriptions" {
  description = "Preserve existing RBAC descriptions exactly during adoption: AzureRM treats a description change as replacement."
  type = object({
    in_keys    = optional(string, "Platform deployment manages only the Palo IN disk-encryption key and its rotation policy in this vault.")
    in_secrets = optional(string, "Platform deployment stores the future Palo IN initial administrator secret in this vault only.")
  })
  default  = {}
  nullable = false
}
variable "key" {
  description = "The single disk key: RSA 2048 with Azure-owned expiration after creation. Keep an existing key's initial date; for a new key supply a reviewed future UTC date."
  type = object({
    name            = string
    expiration_date = string
    not_before_date = optional(string)
    key_opts        = optional(list(string), ["encrypt", "decrypt", "wrapKey", "unwrapKey"])
    rotation_policy = optional(object({
      expire_after         = string
      notify_before_expiry = optional(string, "P30D")
      automatic = object({
        time_after_creation = optional(string)
        time_before_expiry  = optional(string)
      })
    }), { expire_after = "P90D", automatic = { time_after_creation = "P30D" } })
    tags = optional(map(string), {})
  })
  nullable = false
  validation {
    condition     = var.key.expiration_date != null
    error_message = "Supply the initial expiration_date explicitly; it is not a rolling date."
  }
}
variable "des" {
  description = "DiskEncryptionSet naming/tags. Null name uses the unchanged child Naming module. Identity, encryption type, rotation and vault grant are fixed to the IN contract."
  type = object({
    name     = optional(string)
    workload = optional(string, "palo-in")
    tags     = optional(map(string), {})
  })
  default  = {}
  nullable = false
}
variable "deploy_appliances" {
  type        = bool
  default     = false
  nullable    = false
  description = "False adopts/creates only the foundation. True adds module.appliances[0]. Turning it off later is a destruction request, not a migration."
  validation {
    condition     = !var.deploy_appliances || var.appliances != null
    error_message = "appliances configuration is required when deploy_appliances is true."
  }
}
variable "appliances" {
  description = "Optional PaloCluster settings. Required when enabled. No management PIP, internal ILB/encryption, subscription-level monitoring grant or bootstrap payload is exposed by this stack."
  type = object({
    workload          = optional(string, "palo-in")
    subnet_mgmt_id    = string
    subnet_untrust_id = string
    subnet_trust_id   = string
    firewalls = map(object({
      mgmt_ip    = string
      untrust_ip = string
      trust_ip   = string
      zone       = optional(string)
    }))
    vm_size = optional(string, "Standard_D8s_v4")
    vm_image = object({
      publisher = string
      offer     = string
      sku       = string
      version   = string
    })
    panos_version                = string
    accept_marketplace_agreement = optional(bool, false)
    admin_username               = optional(string, "panadmin")
    admin_ssh_public_key         = optional(string)
    os_disk_storage_account_type = optional(string, "Premium_LRS")
    os_disk_size_gb              = optional(number, 80)
    encryption_at_host_enabled   = optional(bool, true)
    accelerated_networking       = optional(bool, true)
    enable_boot_diagnostics      = optional(bool, true)
    boot_diagnostics_storage_uri = optional(string)
    external_load_balancer = optional(object({
      name           = string
      public_ip_name = string
      probe = object({
        port                = number
        interval_in_seconds = optional(number, 5)
        probe_threshold     = optional(number, 2)
      })
      rules = optional(map(object({
        protocol      = string
        frontend_port = number
        backend_port  = number
      })), {})
    }))
    tags = optional(map(string), {})
  })
  default = null
}
