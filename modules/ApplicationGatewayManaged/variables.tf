variable "location" {
  type        = string
  nullable    = false
  description = "Azure region shared by the gateway, WAF policy and public IP."
}
variable "resource_group_name" {
  type        = string
  nullable    = false
  description = "Existing resource group; this module creates no RG or RG lock."
}
variable "subscription_acronym" {
  type        = string
  default     = null
  description = "Naming segment, required when configuration.name is null."
}
variable "environment" {
  type        = string
  default     = null
  description = "Naming segment, required when configuration.name is null."
}
variable "region_code" {
  type        = string
  default     = null
  description = "Naming segment, required when configuration.name is null."
}
variable "workload" {
  type        = string
  default     = null
  description = "Naming segment, required when configuration.name is null."
}
variable "tags" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Common tags; the module owns its stable CreatedOn tag."
}
variable "identity_id" {
  type        = string
  nullable    = false
  description = "The single existing UAMI ARM ID. Its Key Vault Secrets User grant is caller-owned."
  validation {
    condition = (
      can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.ManagedIdentity/userAssignedIdentities/[^/]+$", var.identity_id))
    )
    error_message = "identity_id must identify one user-assigned managed identity."
  }
}
variable "diagnostics" {
  description = "Optional Application Gateway diagnostics only. No other owner may manage the same setting."
  type = object({
    log_analytics_workspace_id = string
    name                       = optional(string, "gateway-diagnostics")
  })
  default = null
}
variable "configuration" {
  description = "Declarative WAF_v2 configuration; explicit bootstrap_mode creates a closed waiting gateway without application inputs. Map keys name nested Azure objects and must remain stable. See README and examples."
  nullable    = false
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
    condition = (
      var.configuration.name != null || alltrue([
        var.subscription_acronym != null, var.environment != null,
        var.region_code != null, var.workload != null
      ])
    )
    error_message = "Provide configuration.name or all four naming segments."
  }
  validation {
    condition = (
      can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.configuration.subnet_id))
    )
    error_message = "configuration.subnet_id must be an existing Application Gateway subnet ARM ID."
  }
  validation {
    condition = (
      try(
        floor(var.configuration.autoscale.min_capacity) == var.configuration.autoscale.min_capacity &&
        floor(var.configuration.autoscale.max_capacity) == var.configuration.autoscale.max_capacity &&
        var.configuration.autoscale.min_capacity >= 0 && var.configuration.autoscale.min_capacity <= 100 &&
        var.configuration.autoscale.max_capacity >= 2 && var.configuration.autoscale.max_capacity <= 125 &&
        var.configuration.autoscale.min_capacity <= var.configuration.autoscale.max_capacity, false
      )
    )
    error_message = "Autoscale requires integral min_capacity 0..100 and max_capacity 2..125, with min <= max."
  }
  validation {
    condition = (
      alltrue([for z in var.configuration.availability_zones : contains(["1", "2", "3"], z)]) && (
        var.configuration.private_frontend_ip == null ? true : can(cidrnetmask(format("%s/32", var.configuration.private_frontend_ip)))
      )
    )
    error_message = "Zones must be selected from 1/2/3 (or empty for non-zonal); a private frontend requires a valid explicit IPv4 address."
  }
  validation {
    condition = (
      contains(["AppGwSslPolicy20220101S", "AppGwSslPolicy20220101"], var.configuration.tls_policy_name)
    )
    error_message = "Only the verified 2022 predefined TLS policies (minimum TLS 1.2) are supported."
  }
  validation {
    condition = (
      alltrue([
        for n in [var.configuration.name, var.configuration.public_ip_name, var.configuration.waf_policy_name] :
        n == null ? true : can(regex("^[A-Za-z][A-Za-z0-9_-]{0,75}$", n))
      ])
    )
    error_message = "Explicit resource names must be 1..76 characters, start with a letter and contain only letters, digits, underscores or hyphens."
  }
  validation {
    condition = (
      alltrue([
        for names in [
          keys(var.configuration.backend_pools), keys(var.configuration.backend_settings),
          keys(var.configuration.certificates), keys(var.configuration.trusted_root_certificates),
          keys(var.configuration.listeners), keys(var.configuration.probes),
          keys(var.configuration.routing_rules), keys(var.configuration.http_redirects)
        ] : alltrue([for n in names : can(regex("^[A-Za-z][A-Za-z0-9_-]{0,69}$", n))]) &&
        length(distinct([for n in names : lower(n)])) == length(names)
      ])
    )
    error_message = "Nested map keys must be 1..70 characters, start with a letter, use letters/digits/_/-, and be unique ignoring case."
  }
  validation {
    condition = (
      var.configuration.bootstrap_mode || try(
        length(var.configuration.backend_pools) > 0 && length(var.configuration.backend_settings) > 0 &&
        length(var.configuration.certificates) > 0 && length(var.configuration.listeners) > 0 &&
        length(var.configuration.probes) > 0 && length(var.configuration.routing_rules) > 0, false
      )
    )
    error_message = "Normal mode requires real pools, HTTPS settings, certificates, HTTPS listeners, probes and routing rules; bootstrap must be explicitly enabled."
  }
  validation {
    condition = !var.configuration.bootstrap_mode || (
      length(var.configuration.backend_pools) == 0 && length(var.configuration.backend_settings) == 0 &&
      length(var.configuration.certificates) == 0 && length(var.configuration.listeners) == 0 &&
      length(var.configuration.probes) == 0 && length(var.configuration.routing_rules) == 0 &&
      length(var.configuration.http_redirects) == 0 && length(var.configuration.trusted_root_certificates) == 0 &&
      length(var.configuration.waf.exclusions) == 0 && length(var.configuration.waf.rule_overrides) == 0 &&
      var.configuration.waf.enabled && var.configuration.waf.mode == "Prevention"
    )
    error_message = "Bootstrap requires all application/redirect/root-certificate maps and WAF exclusions/overrides empty, with WAF enabled in Prevention."
  }
  validation {
    condition = (
      alltrue([
        for p in var.configuration.backend_pools :
        length(p.ip_addresses) + length(p.fqdns) > 0 &&
        alltrue([for ip in p.ip_addresses : can(cidrnetmask(format("%s/32", ip)))]) &&
        alltrue([for f in p.fqdns : can(regex("(?i)^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", f))])
      ])
    )
    error_message = "Backend pools must be nonempty and contain valid IPv4 addresses or DNS FQDNs."
  }
  validation {
    condition = (
      alltrue([
        for uri in var.configuration.certificates :
        can(regex("^https://[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9][.]vault[.]azure[.]net/secrets/[a-zA-Z0-9-]{1,127}/?$", uri))
      ])
    )
    error_message = "Certificates must be versionless https://<vault>.vault.azure.net/secrets/<name> URIs. Certificate URIs, versions, PFX and passwords are rejected."
  }
  validation {
    condition = (
      alltrue([
        for data in var.configuration.trusted_root_certificates :
        can(regex("^[A-Za-z0-9+/]+={0,2}$", data)) && length(data) % 4 == 0
      ])
    )
    error_message = "Trusted roots must be base64-encoded DER public .cer certificates (no PEM or private keys)."
  }
  validation {
    condition = (
      alltrue([
        for s in var.configuration.backend_settings :
        s.protocol == "Https" && s.certificate_chain_validation_enabled && s.sni_validation_enabled &&
        contains(keys(var.configuration.probes), s.probe_key) &&
        alltrue([for k in s.trusted_root_certificate_keys : contains(keys(var.configuration.trusted_root_certificates), k)]) &&
        !(s.host_name != null && s.pick_host_name_from_backend_address) &&
        (s.host_name == null ? true : can(regex("(?i)^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", s.host_name))) &&
        (s.sni_name == null ? true : can(regex("(?i)^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", s.sni_name))) &&
        s.port >= 1 && s.port <= 65535 && floor(s.port) == s.port &&
        s.request_timeout >= 1 && s.request_timeout <= 86400 && floor(s.request_timeout) == s.request_timeout &&
        contains(["Enabled", "Disabled"], s.cookie_based_affinity) &&
        (s.path == null ? true : startswith(s.path, "/"))
      ])
    )
    error_message = "Backend settings require HTTPS with chain/expiry and SNI validation, valid ports/timeouts/hosts and existing probe/root keys."
  }
  validation {
    condition = (
      alltrue([
        for p in var.configuration.probes :
        p.protocol == "Https" && (p.host != null) != p.pick_host_name_from_backend_http_settings &&
        (p.host == null ? true : can(regex("(?i)^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", p.host))) &&
        startswith(p.path, "/") && p.interval >= 1 && p.interval <= 86400 && floor(p.interval) == p.interval &&
        p.timeout >= 1 && p.timeout <= 86400 && floor(p.timeout) == p.timeout &&
        p.unhealthy_threshold >= 1 && p.unhealthy_threshold <= 20 && floor(p.unhealthy_threshold) == p.unhealthy_threshold &&
        (p.port == null ? true : p.port >= 1 && p.port <= 65535 && floor(p.port) == p.port) &&
        length(p.status_codes) > 0 && alltrue([for c in p.status_codes : can(regex("^[1-5][0-9]{2}(-[1-5][0-9]{2})?$", c))])
      ])
    )
    error_message = "Probes require HTTPS, a path, either an explicit host or pick-host, integral port/timing/threshold values and HTTP success status codes."
  }
  validation {
    condition = (
      alltrue([
        for s in var.configuration.backend_settings :
        try(var.configuration.probes[s.probe_key].pick_host_name_from_backend_http_settings, false) ?
        (s.host_name != null || s.pick_host_name_from_backend_address) : true
      ])
    )
    error_message = "A probe that picks its host requires backend host_name or pick_host_name_from_backend_address; otherwise supply the probe host explicitly."
  }
  validation {
    condition = (
      alltrue([
        for l in var.configuration.listeners :
        contains(keys(var.configuration.certificates), l.certificate_key) &&
        contains(["public", "private"], l.frontend) &&
        (l.frontend != "private" || var.configuration.private_frontend_ip != null) &&
        l.port >= 1 && l.port <= 65535 && floor(l.port) == l.port &&
        length(l.host_names) >= 1 && length(l.host_names) <= 5 &&
        alltrue([for h in l.host_names : can(regex("(?i)^([*][.])?([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$", h))])
      ])
    )
    error_message = "Each HTTPS listener needs an existing certificate key, 1..5 DNS hostnames, a valid port and an available frontend."
  }
  validation {
    condition = (
      var.configuration.bootstrap_mode || (
        alltrue([
          for r in var.configuration.routing_rules :
          contains(keys(var.configuration.listeners), r.listener_key) &&
          contains(keys(var.configuration.backend_pools), r.backend_pool_key) &&
          contains(keys(var.configuration.backend_settings), r.backend_settings_key)
        ]) && length(distinct([for r in var.configuration.routing_rules : r.listener_key])) == length(var.configuration.routing_rules) &&
        toset([for r in var.configuration.routing_rules : r.listener_key]) == toset(keys(var.configuration.listeners))
      )
    )
    error_message = "Routing rules must reference existing HTTPS listeners/pools/settings and route every HTTPS listener exactly once."
  }
  validation {
    condition = (
      alltrue([
        for r in var.configuration.http_redirects :
        contains(keys(var.configuration.listeners), r.target_listener_key) &&
        contains(["public", "private"], r.frontend) &&
        (r.frontend != "private" || var.configuration.private_frontend_ip != null) &&
        r.port >= 1 && r.port <= 65535 && floor(r.port) == r.port
      ])
    )
    error_message = "HTTP redirects must target an existing HTTPS listener and use an available frontend/valid port."
  }
  validation {
    condition = (
      (
        length(distinct(concat(
          [for r in var.configuration.routing_rules : r.priority],
          [for r in var.configuration.http_redirects : r.priority]
        ))) == length(var.configuration.routing_rules) + length(var.configuration.http_redirects)
        ) && alltrue([
          for p in concat([for r in var.configuration.routing_rules : r.priority], [for r in var.configuration.http_redirects : r.priority]) :
          p >= 1 && p <= 20000 && floor(p) == p
      ])
    )
    error_message = "Every routing/redirect priority must be a unique integer from 1 to 20000."
  }
  validation {
    condition = (
      length(distinct(flatten([
        for l in var.configuration.listeners : [for h in l.host_names : format("%s|%s|%s", l.frontend, l.port, lower(h))]
      ]))) == length(flatten([for l in var.configuration.listeners : tolist(l.host_names)])) &&
      alltrue([for r in var.configuration.http_redirects : alltrue([
        for l in var.configuration.listeners : r.frontend != l.frontend || r.port != l.port
        ])]) && alltrue([for k in keys(var.configuration.http_redirects) :
        !contains([for n in keys(var.configuration.listeners) : lower(n)], lower(format("redirect-%s", k))) &&
        !contains([for n in keys(var.configuration.routing_rules) : lower(n)], lower(format("redirect-%s", k)))
      ])
    )
    error_message = "Listener host/frontend/port combinations must be unique; HTTP ports cannot overlap HTTPS and generated redirect names must not collide."
  }
  validation {
    condition = length(distinct(flatten([
      for r in var.configuration.http_redirects : [for h in try(var.configuration.listeners[r.target_listener_key].host_names, []) : format("%s|%s|%s", r.frontend, r.port, lower(h))]
      ]))) == length(flatten([
      for r in var.configuration.http_redirects : tolist(try(var.configuration.listeners[r.target_listener_key].host_names, []))
    ]))
    error_message = "HTTP redirect listeners cannot duplicate the same frontend/port/host combination."
  }
  validation {
    condition = (
      var.configuration.waf.enabled && contains(["Prevention", "Detection"], var.configuration.waf.mode) &&
      contains(["2.1", "2.2"], var.configuration.waf.default_rule_set_version) &&
      var.configuration.waf.bot_manager_rule_set_version == "1.1"
    )
    error_message = "WAF must remain enabled in Prevention or explicit Detection, with DRS 2.1/2.2 and Bot Manager 1.1."
  }
  validation {
    condition = (
      alltrue([for o in var.configuration.waf.rule_overrides :
        contains(["drs", "bot"], o.rule_set) && trimspace(o.rule_group_name) != "" && length(o.rules) > 0 &&
        alltrue([for id, r in o.rules : can(regex("^[0-9]+$", id)) && (r.action == null ? true : contains(["Allow", "Block", "Log", "AnomalyScoring"], r.action))])
      ]) && length(distinct([for o in var.configuration.waf.rule_overrides : format("%s|%s", o.rule_set, o.rule_group_name)])) == length(var.configuration.waf.rule_overrides)
    )
    error_message = "Overrides must target unique ruleset/groups and explicit numeric rule IDs; empty whole-group overrides are not allowed."
  }
  validation {
    condition = (
      alltrue([for e in var.configuration.waf.exclusions :
        contains(["drs", "bot"], e.rule_set) && trimspace(e.rule_group_name) != "" &&
        contains(["RequestArgKeys", "RequestArgNames", "RequestArgValues", "RequestCookieKeys", "RequestCookieNames", "RequestCookieValues", "RequestHeaderKeys", "RequestHeaderNames", "RequestHeaderValues"], e.match_variable) &&
        contains(["Equals", "Contains", "StartsWith", "EndsWith"], e.selector_match_operator) &&
        trimspace(e.selector) != "" && length(e.rule_ids) > 0 && alltrue([for id in e.rule_ids : can(regex("^[0-9]+$", id))])
      ])
    )
    error_message = "Exclusions must target a selector and explicit rule IDs/group in drs/bot. Global exclusions and EqualsAny are not allowed."
  }
}
