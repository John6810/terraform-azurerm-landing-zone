variable "subscription_acronym" {
  type        = string
  nullable    = false
  description = "Naming acronym."
}
variable "environment" {
  type        = string
  nullable    = false
  description = "Naming environment."
}
variable "region_code" {
  type        = string
  nullable    = false
  description = "Naming region code."
}
variable "workload" {
  type        = string
  default     = "waf"
  nullable    = false
  description = "Naming workload for the vault PE, identity and gateway."
}
variable "location" {
  type        = string
  nullable    = false
  description = "Common Azure region."
}
variable "resource_group_name" {
  type        = string
  nullable    = false
  description = "Existing resource group; its lock remains caller-owned."
}
variable "tenant_id" {
  type        = string
  default     = null
  description = "Vault tenant ID; null uses the existing child provider lookup."
}
variable "tags" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Common tags, merged with component tags."
}
variable "vault" {
  description = "Dedicated Standard certificate vault and PE. Public access and all trusted-service/service-endpoint bypasses are disabled."
  type = object({
    name                             = string
    subnet_id                        = string
    private_dns_zone_ids             = list(string)
    pe_private_ip_address            = optional(string)
    pe_custom_network_interface_name = optional(string)
    kv_suffix                        = optional(string)
    soft_delete_retention_days       = optional(number, 90)
    purge_protection_enabled         = optional(bool, true)
    tags                             = optional(map(string), {})
  })
  nullable = false
  validation {
    condition     = try(trimspace(var.vault.name) != "", false)
    error_message = "vault.name must be an explicit nonempty dedicated vault name."
  }
  validation {
    condition     = try(length(var.vault.private_dns_zone_ids) > 0 && alltrue([for id in var.vault.private_dns_zone_ids : can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/privateDnsZones/privatelink[.]vaultcore[.]azure[.]net$", id))]), false)
    error_message = "Supply the existing privatelink.vaultcore.azure.net private DNS zone IDs; the stack does not manage VNet links."
  }
  validation {
    condition     = var.vault.pe_private_ip_address == null ? true : can(cidrnetmask(format("%s/32", var.vault.pe_private_ip_address)))
    error_message = "An optional static PE address must be a valid IPv4 reserved by the caller."
  }
}
variable "identity" {
  description = "The certificate reader UAMI. Its only grant is Key Vault Secrets User on this vault."
  type = object({
    name = string
    tags = optional(map(string), {})
  })
  nullable = false
  validation {
    condition     = try(trimspace(var.identity.name) != "", false)
    error_message = "identity.name must be an explicit nonempty UAMI name."
  }
}
variable "diagnostics" {
  description = "Optional common Log Analytics destination; vault/gateway toggles control exactly one setting per target. Gateway diagnostics are created inside module.gateway[0]."
  type = object({
    log_analytics_workspace_id = string
    vault                      = optional(bool, true)
    gateway                    = optional(bool, true)
    vault_name                 = optional(string, "vault-diagnostics")
    gateway_name               = optional(string, "gateway-diagnostics")
    vault_log_category_group   = optional(string)
  })
  default = null
  validation {
    condition = var.diagnostics == null ? true : (
      var.diagnostics.vault_log_category_group == null ? true :
      contains(["audit", "allLogs"], var.diagnostics.vault_log_category_group)
    )
    error_message = "diagnostics.vault_log_category_group must be null, audit or allLogs."
  }
}
variable "public_ip" {
  description = "Optional independently owned Standard/Regional/Static IPv4 reservation. Null preserves the historical gateway-owned IP. Removing a configured reservation requests its destruction."
  type = object({
    name               = string
    availability_zones = set(string)
    tags               = optional(map(string), {})
  })
  default  = null
  nullable = true

  validation {
    condition     = var.public_ip == null ? true : can(regex("^[A-Za-z][A-Za-z0-9_-]{0,75}$", var.public_ip.name))
    error_message = "public_ip.name must be 1..76 characters, start with a letter and contain only letters, digits, underscores or hyphens."
  }
  validation {
    condition     = var.public_ip == null ? true : try(alltrue([for z in var.public_ip.availability_zones : contains(["1", "2", "3"], z)]), false)
    error_message = "public_ip.availability_zones must be an explicit non-null set selected from 1/2/3, or empty for a non-zonal region."
  }
  validation {
    condition = var.public_ip == null || var.gateway == null ? true : try(
      length(setsubtract(var.gateway.availability_zones, var.public_ip.availability_zones)) == 0 &&
      (var.gateway.public_ip_name == null ? true : lower(var.gateway.public_ip_name) == lower(var.public_ip.name)), false
    )
    error_message = "The reserved public IP must cover all gateway zones; gateway.public_ip_name, if set, must match public_ip.name."
  }
}

variable "gateway" {
  description = "Null creates the private foundation and any explicit public_ip reservation. Otherwise the normal HTTPS or explicit closed bootstrap ApplicationGatewayManaged configuration; see its schema. Turning this back to null requests destruction, not a migration."
  default     = null
  # Keep this type identical to ApplicationGatewayManaged.configuration.
  type = object({
    bootstrap_mode     = optional(bool, false)
    name               = optional(string)
    public_ip_name     = optional(string)
    waf_policy_name    = optional(string)
    subnet_id          = string
    availability_zones = set(string)
    autoscale = object({
      min_capacity = number
      max_capacity = number
    })
    private_frontend_ip = optional(string)
    http2_enabled       = optional(bool, true)
    tls_policy_name     = optional(string, "AppGwSslPolicy20220101S")
    backend_pools = optional(map(object({
      ip_addresses = optional(set(string), [])
      fqdns        = optional(set(string), [])
    })), {})
    backend_settings = optional(map(object({
      port                                 = optional(number, 443)
      protocol                             = optional(string, "Https")
      probe_key                            = string
      host_name                            = optional(string)
      pick_host_name_from_backend_address  = optional(bool, false)
      sni_name                             = optional(string)
      certificate_chain_validation_enabled = optional(bool, true)
      sni_validation_enabled               = optional(bool, true)
      trusted_root_certificate_keys        = optional(set(string), [])
      request_timeout                      = optional(number, 30)
      cookie_based_affinity                = optional(string, "Disabled")
      path                                 = optional(string)
    })), {})
    # URI references only; no PFX, password or private-key input.
    certificates = optional(map(string), {})
    # Base64-encoded DER PUBLIC root certificates (.cer), never private keys.
    trusted_root_certificates = optional(map(string), {})
    listeners = optional(map(object({
      certificate_key = string
      host_names      = set(string)
      frontend        = optional(string, "public")
      port            = optional(number, 443)
    })), {})
    probes = optional(map(object({
      path                                      = string
      host                                      = optional(string)
      pick_host_name_from_backend_http_settings = optional(bool, false)
      protocol                                  = optional(string, "Https")
      port                                      = optional(number)
      interval                                  = optional(number, 30)
      timeout                                   = optional(number, 30)
      unhealthy_threshold                       = optional(number, 3)
      status_codes                              = optional(list(string), ["200-399"])
    })), {})
    routing_rules = optional(map(object({
      listener_key         = string
      backend_pool_key     = string
      backend_settings_key = string
      priority             = number
    })), {})
    # A redirect creates an HTTP listener plus a Permanent redirect to HTTPS.
    # Application HTTP listeners cannot route directly to a backend.
    http_redirects = optional(map(object({
      target_listener_key = string
      frontend            = optional(string, "public")
      port                = optional(number, 80)
      priority            = number
    })), {})
    waf = optional(object({
      enabled                      = optional(bool, true)
      mode                         = optional(string, "Prevention")
      default_rule_set_version     = optional(string, "2.2")
      bot_manager_rule_set_version = optional(string, "1.1")
      rule_overrides = optional(map(object({
        rule_set        = optional(string, "drs")
        rule_group_name = string
        rules = map(object({
          enabled = optional(bool, true)
          action  = optional(string)
        }))
      })), {})
      exclusions = optional(map(object({
        rule_set                = optional(string, "drs")
        match_variable          = string
        selector                = string
        selector_match_operator = optional(string, "Equals")
        rule_group_name         = string
        rule_ids                = set(string)
      })), {})
    }), {})
    lock = optional(object({
      kind = optional(string, "CanNotDelete")
      name = optional(string)
    }))
  })
  validation {
    condition = var.gateway == null ? true : alltrue([
      for uri in values(var.gateway.certificates) :
      try(startswith(lower(uri), format("https://%s.vault.azure.net/secrets/", lower(var.vault.name))), false)
    ])
    error_message = "Every listener certificate must reference a secret in this stack's dedicated vault."
  }
}
