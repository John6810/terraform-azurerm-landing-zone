variable "name" {
  description = "Explicit globally unique API Management service name. Null uses the repository Naming convention."
  type        = string
  default     = null

  validation {
    condition     = var.name == null ? true : can(regex("^[a-zA-Z]([a-zA-Z0-9-]{0,48}[a-zA-Z0-9])?$", var.name))
    error_message = "name must contain 1-50 letters, digits or hyphens, start with a letter and end with a letter or digit."
  }
  validation {
    condition     = var.name != null || alltrue([for v in [var.subscription_acronym, var.environment, var.region_code, var.workload] : v != null])
    error_message = "Provide name or all four naming inputs: subscription_acronym, environment, region_code and workload."
  }
}

variable "subscription_acronym" {
  description = "Subscription acronym used by Naming when name is null."
  type        = string
  default     = null
}

variable "environment" {
  description = "Environment used by Naming when name is null."
  type        = string
  default     = null
}

variable "region_code" {
  description = "Region abbreviation used by Naming when name is null."
  type        = string
  default     = null
}

variable "workload" {
  description = "Workload segment used by Naming when name is null."
  type        = string
  default     = null
}

variable "resource_group_name" {
  description = "Name of the existing resource group. This module does not create a resource group."
  type        = string
  nullable    = false
}

variable "location" {
  description = "Azure region, for example germanywestcentral. SKU availability and capacity must be checked by the consumer."
  type        = string
  nullable    = false
}

variable "publisher_name" {
  description = "Publisher/company name."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.publisher_name) != "" && length(var.publisher_name) <= 100
    error_message = "publisher_name must contain 1-100 characters and not be blank."
  }
}

variable "publisher_email" {
  description = "Publisher contact email address."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.publisher_email)) && length(var.publisher_email) <= 100
    error_message = "publisher_email must be an email address of at most 100 characters."
  }
}

variable "sku_name" {
  description = "AzureRM SKU and capacity, for example StandardV2_1. Consumption requires Consumption_0; Developer requires Developer_1."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^(Consumption_0|Developer_1|(Basic|BasicV2|Standard|StandardV2|Premium|PremiumV2)_[1-9][0-9]*)$", var.sku_name))
    error_message = "Use Consumption_0, Developer_1 or Basic/BasicV2/Standard/StandardV2/Premium/PremiumV2 with a positive integer capacity (for example StandardV2_1)."
  }
}

variable "public_network_access_enabled" {
  description = "Allow public network access. True is required for initial creation; set false only after an approved Private Endpoint exists. This primitive does not automate that sequence."
  type        = bool
  default     = true
  nullable    = false
}

variable "virtual_network_type" {
  description = "Native AzureRM network mode: None, External or Internal. StandardV2 outbound integration uses External. This setting alone does not create Private Link."
  type        = string
  default     = "None"
  nullable    = false

  validation {
    condition     = contains(["None", "External", "Internal"], var.virtual_network_type)
    error_message = "virtual_network_type must be None, External or Internal."
  }
  validation {
    condition     = (var.virtual_network_type == "None") == (var.virtual_network_configuration == null)
    error_message = "virtual_network_configuration is required for External/Internal and must be null for None."
  }
  validation {
    condition = (
      var.virtual_network_type == "None" ||
      can(regex("^(Developer|Premium|PremiumV2)_", var.sku_name)) ||
      (var.virtual_network_type == "External" && startswith(var.sku_name, "StandardV2_"))
    )
    error_message = "VNet networking requires Developer/Premium/PremiumV2, or StandardV2 in External mode for outbound integration."
  }
}

variable "virtual_network_configuration" {
  description = "Caller-owned VNet subnet configuration. StandardV2 requires a dedicated subnet delegated to Microsoft.Web/serverFarms in the same subscription and region."
  type        = object({ subnet_id = string })
  default     = null

  validation {
    condition     = var.virtual_network_configuration == null ? true : can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft\\.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.virtual_network_configuration.subnet_id))
    error_message = "virtual_network_configuration.subnet_id must be a full subnet ARM ID."
  }
}

variable "identity" {
  description = "Optional managed identity. UserAssigned types require existing identity_ids; no identities or role assignments are created by this module."
  type = object({
    type         = string
    identity_ids = optional(set(string), [])
  })
  default = null

  validation {
    condition = var.identity == null ? true : (
      contains(["SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], var.identity.type) &&
      (var.identity.type == "SystemAssigned" ? length(var.identity.identity_ids) == 0 : length(var.identity.identity_ids) > 0) &&
      alltrue([for id in var.identity.identity_ids : can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft\\.ManagedIdentity/userAssignedIdentities/[^/]+$", id))])
    )
    error_message = "identity.type must be SystemAssigned (without identity_ids), UserAssigned or SystemAssigned, UserAssigned (with valid existing UAMI IDs)."
  }
}

variable "public_ip_address_id" {
  description = "Optional existing Standard IPv4 public IP for a classic Developer/Premium service in a VNet."
  type        = string
  default     = null

  validation {
    condition = var.public_ip_address_id == null ? true : (
      can(regex("(?i)^/subscriptions/[0-9a-f-]{36}/resourceGroups/[^/]+/providers/Microsoft\\.Network/publicIPAddresses/[^/]+$", var.public_ip_address_id)) &&
      can(regex("^(Developer|Premium)_", var.sku_name)) && var.virtual_network_type != "None"
    )
    error_message = "public_ip_address_id requires a valid public IP ARM ID, classic Developer/Premium SKU and External/Internal networking."
  }
}

variable "zones" {
  description = "Optional availability zones for classic Premium. Zone availability and required capacity depend on the region."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = length(var.zones) == 0 || (startswith(var.sku_name, "Premium_") && alltrue([for z in var.zones : contains(["1", "2", "3"], z)]) && length(distinct(var.zones)) == length(var.zones))
    error_message = "zones must be distinct values 1, 2 or 3 and are supported only with the classic Premium SKU."
  }
}

variable "client_certificate_enabled" {
  description = "Enforce gateway client certificates for the Consumption tier only. Defaults to false."
  type        = bool
  default     = false
  nullable    = false

  validation {
    condition     = !var.client_certificate_enabled || var.sku_name == "Consumption_0"
    error_message = "client_certificate_enabled is supported only with Consumption_0."
  }
}

variable "notification_sender_email" {
  description = "Optional notification sender email; null leaves the AzureRM default."
  type        = string
  default     = null
}

variable "min_api_version" {
  description = "Optional minimum allowed ARM API version for managing the service, not the version used by this module."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags applied to the API Management service."
  type        = map(string)
  default     = {}
  nullable    = false
}
