###############################################################
# MODULE: CognitiveAccount - Variables
# Microsoft Foundry account (Microsoft.CognitiveServices/accounts,
# kind = AIServices) + projects + model deployments + PE + CMK.
#
# ⚠️ HARDENING DEFAULTS ARE LOAD-BEARING. Eight ALZ policies DECLARE Deny/Modify
# effects on the permissive provider defaults for these accounts (Enforce-Guardrails-
# OpenAI / -CognitiveServices, Enforce-Encryption-CMK). The defaults below are the
# HARDENED values those policies expect. NOTE: the assignments are DoNotEnforce today
# (read 2026-09-16), so a permissive default is NOT refused at apply — it just makes
# the account born non-compliant and unmodifiable once the assignments move to Default
# (plus silent un-hardening on a provider bump, cf. the ACR
# azuread_authentication_as_arm_policy_enabled incident). Do not "relax" them.
###############################################################

###############################################################
# NAMING / IDENTITY
###############################################################
variable "name" {
  type        = string
  default     = null
  description = "Explicit account name override. If null, computed via ../Naming (result.cognitive_account.name, prefix 'cog')."

  validation {
    condition     = var.name == null || can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{1,62}[a-zA-Z0-9]$", var.name))
    error_message = "name must be 2-64 chars, alphanumerics and hyphens, not start/end with a hyphen."
  }

  validation {
    condition     = var.name != null || (var.subscription_acronym != null && var.environment != null && var.region_code != null && var.workload != null)
    error_message = "Either `name` is set, or all of subscription_acronym / environment / region_code / workload must be provided (convention naming)."
  }
}

variable "subscription_acronym" {
  type        = string
  default     = null
  description = "Subscription acronym (e.g. app, mgm)."
  validation {
    condition     = var.subscription_acronym == null || can(regex("^[a-z]{2,5}$", var.subscription_acronym))
    error_message = "subscription_acronym must be 2 to 5 lowercase letters."
  }
}

variable "environment" {
  type        = string
  default     = null
  description = "Environment (e.g. prod, nprd)."
  validation {
    condition     = var.environment == null || can(regex("^[a-z]{2,4}$", var.environment))
    error_message = "environment must be 2 to 4 lowercase letters."
  }
}

variable "region_code" {
  type        = string
  default     = null
  description = "Region code (e.g. gwc, weu)."
  validation {
    condition     = var.region_code == null || can(regex("^[a-z]{2,5}$", var.region_code))
    error_message = "region_code must be 2 to 5 lowercase letters."
  }
}

variable "workload" {
  type        = string
  default     = null
  description = "Workload name (e.g. foundry, codex)."
  validation {
    condition     = var.workload == null || can(regex("^[a-z0-9][a-z0-9-]{0,20}$", var.workload))
    error_message = "workload must be 1-21 chars: lowercase letters, digits, hyphens."
  }
}

variable "location" {
  type        = string
  description = "Azure region. MUST match the Key Vault's region when CMK is used (Azure constraint)."
  nullable    = false
}

variable "resource_group_name" {
  type        = string
  description = "Resource group name."
  nullable    = false
}

variable "custom_subdomain_name" {
  type        = string
  default     = null
  description = <<-EOT
  Custom subdomain — REQUIRED for private endpoints, Entra token auth, and network_acls.
  Default = the computed account name. ⚠️ ForceNew: changing it RECREATES the account, so
  it is derived once from the name — never wire it from a volatile input.
  EOT
}

variable "sku_name" {
  type        = string
  default     = "S0"
  description = "Account SKU. S0 is standard for AIServices."
}

###############################################################
# HARDENING — defaults are the policy-compliant values (see header)
###############################################################
variable "local_auth_enabled" {
  type        = bool
  default     = false
  description = "Key-based (local) auth. Default false — the compliant value Deny-Cognitive-Services-Local-Auth (+Modify) expects. Entra auth via the account identity + RBAC instead. Maps to disableLocalAuth=true."
  nullable    = false
}

variable "public_network_access_enabled" {
  type        = bool
  default     = false
  description = "Public network access. Default false — Modify-Cognitive-Services-Public-Network-Access. Reach the account via its private endpoint."
  nullable    = false
}

variable "outbound_network_access_restricted" {
  type        = bool
  default     = true
  description = "Restrict outbound network access from the account. Default true — the compliant value Deny-OpenAi-OutboundNetworkAccess expects. ⚠️ With CMK, this REQUIRES fqdns to allow the Key Vault host (see fqdns)."
  nullable    = false
}

variable "fqdns" {
  type        = list(string)
  default     = []
  nullable    = false
  description = <<-EOT
  Outbound FQDN allowlist — maps to allowedFqdnList, applied when
  outbound_network_access_restricted = true. With the restriction ON and this list EMPTY, the
  account can reach NOTHING — including its own Key Vault, so a CMK-encrypted account fails to
  CREATE with a misleading "401 NetworkSecurityPerimeterTrafficDenied" (there is no NSP; the real
  culprit is this empty allowlist).

  When customer_managed_key is set, this MUST contain the vault host, e.g.
  "kv-app-prod-gwc-ai.vault.azure.net". A token endpoint ("login.microsoftonline.com") and/or the
  privatelink host may also be required — validate at first apply, see README "CMK".
  EOT
}

variable "network_acls" {
  description = <<-EOT
  Network ACLs. Emitted by default with default_action = Deny — the compliant value
  Deny-OpenAi-NetworkAcls expects. Requires custom_subdomain_name (always set by this module).
  EOT
  type = object({
    default_action = optional(string, "Deny")
    bypass         = optional(string, "AzureServices")
    ip_rules       = optional(list(string), [])
    virtual_network_rules = optional(list(object({
      subnet_id                            = string
      ignore_missing_vnet_service_endpoint = optional(bool, false)
    })), [])
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["Allow", "Deny"], var.network_acls.default_action)
    error_message = "network_acls.default_action must be 'Allow' or 'Deny' (policy requires 'Deny')."
  }
  validation {
    condition     = contains(["AzureServices", "None"], var.network_acls.bypass)
    error_message = "network_acls.bypass must be 'AzureServices' or 'None'."
  }
}

###############################################################
# IDENTITY — mandatory (Deny-Cognitive-Services-Managed-Identity, Deny)
###############################################################
variable "identity_type" {
  type        = string
  default     = "UserAssigned"
  description = <<-EOT
  Managed identity type — an identity is MANDATORY (declared Deny). One of "SystemAssigned",
  "UserAssigned", or "SystemAssigned, UserAssigned". Default "UserAssigned": CMK on these
  accounts wants the key at CREATION, and a system-assigned identity's principal_id only
  exists AFTER creation — so a pre-created UAMI (granted on the key first) is the primary CMK
  path (and the only one that stays a single apply if CognitiveServicesCMK moves to Default).
  See README "CMK — chicken-and-egg".
  EOT
  nullable    = false
  validation {
    condition     = contains(["SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], var.identity_type)
    error_message = "identity_type must be 'SystemAssigned', 'UserAssigned', or 'SystemAssigned, UserAssigned'."
  }
}

variable "identity_ids" {
  type        = list(string)
  default     = []
  description = "User-Assigned Identity resource IDs. REQUIRED (>=1) when identity_type includes UserAssigned."
  nullable    = false
}

###############################################################
# CUSTOMER-MANAGED KEY (CMK)
###############################################################
variable "customer_managed_key" {
  description = <<-EOT
  CMK encryption. Policy CognitiveServicesCMK (declared Deny) wants a customer key — an account
  without CMK is non-compliant. Its assignment is DoNotEnforce today, so an account without CMK
  still applies; kept optional for the bootstrap flow (create without CMK, grant the identity on
  the key, then add CMK — no exemption needed while DoNotEnforce; see README).

  - key_vault_key_id   : versioned or versionless Key Vault key ID. Key must be RSA/RSA-HSM 2048
                         (not 4096); vault needs soft-delete + purge protection, same region + tenant.
  - identity_client_id : client_id of the UAMI that unwraps the key. Set for the UAMI CMK path;
                         omit for system-assigned CMK. The UAMI needs 'Key Vault Crypto Service
                         Encryption User' on the key BEFORE the account is created.
  EOT
  type = object({
    key_vault_key_id   = string
    identity_client_id = optional(string)
  })
  default = null
}

###############################################################
# CONTENT — projects & model deployments
###############################################################
variable "projects" {
  description = "Foundry projects (map, key = arbitrary). name defaults to the key."
  type = map(object({
    name         = optional(string)
    display_name = optional(string)
    description  = optional(string)
  }))
  default  = {}
  nullable = false
}

variable "deployments" {
  description = <<-EOT
  Model deployments (map, key = arbitrary).

  - sku_capacity is in the MODEL'S QUOTA UNIT, not tokens. For the gpt-5/gpt-6 family the unit
    is "one thousand tokens per minute", so capacity = 100 means 100,000 TPM. Do NOT write
    100000 — it would exhaust the subscription quota at once.
  - version_upgrade_option defaults to "NoAutoUpgrade": the PROVIDER default
    ("OnceNewDefaultVersionAvailable") auto-swaps the model under users — for a code-review
    platform that silently changes verdicts. Opt into auto-upgrade explicitly if you want it.
  EOT
  type = map(object({
    name                   = string
    model_name             = string
    model_version          = optional(string)
    model_format           = optional(string, "OpenAI")
    sku_name               = optional(string, "GlobalStandard")
    sku_capacity           = optional(number)
    rai_policy_name        = optional(string)
    version_upgrade_option = optional(string, "NoAutoUpgrade")
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for d in values(var.deployments) :
      contains(["OnceNewDefaultVersionAvailable", "OnceCurrentVersionExpired", "NoAutoUpgrade"], d.version_upgrade_option)
    ])
    error_message = "version_upgrade_option must be OnceNewDefaultVersionAvailable, OnceCurrentVersionExpired, or NoAutoUpgrade."
  }

  # sku_capacity is kept optional (the module doesn't force it) but is effectively required by
  # every documented deployment path — omitting it sends null and typically fails at apply.
  # At minimum reject a nonsensical <=0.
  validation {
    condition     = alltrue([for d in values(var.deployments) : d.sku_capacity == null || d.sku_capacity > 0])
    error_message = "deployments[*].sku_capacity, when set, must be > 0 (it is the model's quota unit — required for most deployment SKUs)."
  }
}

###############################################################
# PRIVATE ENDPOINTS — delegated to ../PrivateEndpoint (subresource "account")
# ⚠️ THREE privatelink zones: openai / cognitiveservices / services.ai. Do NOT
# rely on the ALZ DINE (Deploy-Private-DNS-Zones): its template lays only ONE zone,
# so it can never cover all three — pass private_dns_zone_ids (see README). The
# applying principal needs Private DNS Zone Contributor on each zone.
###############################################################
variable "private_endpoints" {
  description = <<-EOT
  Map of Private Endpoints (key arbitrary). Each targets sub-resource `account`. Provide
  private_dns_zone_ids with ALL THREE zones: privatelink.openai.azure.com,
  privatelink.cognitiveservices.azure.com, privatelink.services.ai.azure.com.

  - subnet_id                     : (Required) PE subnet.
  - name                          : (Optional) defaults to pe-{account}-{key}.
  - private_dns_zone_ids          : (Optional) the three zone IDs (see above). No ALZ DINE can
                                     cover all three (single-zone template), so provide them; the
                                     applying principal needs Private DNS Zone Contributor on each.
  - private_ip_address            : (Optional) static IPv4.
  - member_name                   : (Optional) defaults to "account".
  - custom_network_interface_name : (Optional).
  - tags                          : (Optional).
  EOT
  type = map(object({
    subnet_id                     = string
    name                          = optional(string)
    private_dns_zone_ids          = optional(list(string))
    private_ip_address            = optional(string)
    member_name                   = optional(string, "account")
    custom_network_interface_name = optional(string)
    tags                          = optional(map(string), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for pe in var.private_endpoints : can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", pe.subnet_id))])
    error_message = "Each private endpoint subnet_id must be a valid subnet resource ID."
  }
}

###############################################################
# DIAGNOSTIC SETTINGS — delegated to ../DiagnosticSettings
# Required by Aine-Cognitive-Services-Resource-Logs (AuditIfNotExists).
# target_resource_id is injected by the module (= this account).
###############################################################
variable "diagnostic_settings" {
  description = <<-EOT
  Map of diagnostic settings (key arbitrary), forwarded to ../DiagnosticSettings with
  target_resource_id set to this account. Provide at least one destination + at least one of
  logs/log_groups/metrics. Use log_groups = ["allLogs"] + metrics = ["AllMetrics"] to satisfy
  Aine-Cognitive-Services-Resource-Logs.
  EOT
  type = map(object({
    name                            = optional(string, "diag")
    logs                            = optional(list(string), [])
    log_groups                      = optional(list(string), ["allLogs"])
    metrics                         = optional(list(string), ["AllMetrics"])
    log_analytics_workspace_id      = optional(string)
    log_analytics_destination_type  = optional(string, "Dedicated")
    storage_account_id              = optional(string)
    event_hub_authorization_rule_id = optional(string)
    event_hub_name                  = optional(string)
    marketplace_partner_resource_id = optional(string)
  }))
  default  = {}
  nullable = false
}

###############################################################
# RBAC & LOCK
###############################################################
variable "role_assignments" {
  description = "Map of role assignments on this account (key arbitrary). Same shape as ContainerRegistry."
  type = map(object({
    role_definition_id_or_name             = string
    principal_id                           = string
    principal_type                         = optional(string)
    condition                              = optional(string)
    condition_version                      = optional(string)
    description                            = optional(string)
    skip_service_principal_aad_check       = optional(bool, false)
    delegated_managed_identity_resource_id = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for ra in values(var.role_assignments) :
      ra.principal_type == null || contains(["User", "Group", "ServicePrincipal"], ra.principal_type)
    ])
    error_message = "principal_type must be User, Group, or ServicePrincipal (or null for auto-detect)."
  }
}

variable "lock" {
  type = object({
    kind = string
    name = optional(string)
  })
  default     = null
  description = "Optional management lock (CanNotDelete / ReadOnly). Note: the account also carries prevent_destroy = true (like ContainerRegistry)."
  validation {
    condition     = var.lock == null ? true : contains(["CanNotDelete", "ReadOnly"], var.lock.kind)
    error_message = "lock.kind must be either 'CanNotDelete' or 'ReadOnly'."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags."
  default     = {}
  nullable    = false
}
