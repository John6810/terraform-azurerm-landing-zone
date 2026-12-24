resource "time_static" "time" {}

module "naming" {
  source   = "../Naming"
  for_each = var.configuration.name == null ? toset(["this"]) : toset([])

  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  workload             = var.workload
}

locals {
  name            = var.configuration.name != null ? var.configuration.name : module.naming["this"].result.application_gateway.name
  public_ip_name  = coalesce(var.configuration.public_ip_name, format("pip-%s", local.name))
  waf_policy_name = coalesce(var.configuration.waf_policy_name, format("waf-%s", local.name))
  tags            = merge(var.tags, { CreatedOn = formatdate("DD-MM-YYYY hh:mm", timeadd(time_static.time.id, "1h")) })
  frontend_ports  = var.configuration.bootstrap_mode ? toset(["80"]) : toset([for p in concat([for l in var.configuration.listeners : l.port], [for r in var.configuration.http_redirects : r.port]) : tostring(p)])
  waf_rulesets = {
    drs = { type = "Microsoft_DefaultRuleSet", version = var.configuration.waf.default_rule_set_version }
    bot = { type = "Microsoft_BotManagerRuleSet", version = var.configuration.waf.bot_manager_rule_set_version }
  }
}

resource "azurerm_public_ip" "this" {
  count = var.existing_public_ip == null ? 1 : 0

  name                = local.public_ip_name
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = var.configuration.availability_zones
  tags                = local.tags
}

resource "azurerm_web_application_firewall_policy" "this" {
  # checkov:skip=CKV_AZURE_135: The check recognizes legacy OWASP versions, not the Microsoft DRS 2.2 ruleset requested for this new variant. DRS/Bot rules are asserted in mock and native offline plans; existing policies are unchanged.
  name                = local.waf_policy_name
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = local.tags

  policy_settings {
    enabled                          = true
    mode                             = var.configuration.waf.mode
    request_body_check               = true
    request_body_enforcement         = true
    file_upload_enforcement          = true
    file_upload_limit_in_mb          = 100
    max_request_body_size_in_kb      = 128
    request_body_inspect_limit_in_kb = 128
  }
  # Closed waiting configuration only. No caller-controlled bypass or tuning.
  # The NSG remains caller-owned; this rule acts only on requests reaching WAF.
  dynamic "custom_rules" {
    for_each = var.configuration.bootstrap_mode ? [true] : []
    content {
      name      = "BootstrapBlockAll"
      priority  = 1
      rule_type = "MatchRule"
      action    = "Block"
      enabled   = true
      match_conditions {
        match_variables {
          variable_name = "RequestUri"
        }
        operator           = "Regex"
        match_values       = [".*"]
        negation_condition = false
      }
    }
  }
  managed_rules {
    dynamic "managed_rule_set" {
      for_each = local.waf_rulesets
      content {
        type    = managed_rule_set.value.type
        version = managed_rule_set.value.version
        dynamic "rule_group_override" {
          for_each = { for k, v in var.configuration.waf.rule_overrides : k => v if v.rule_set == managed_rule_set.key }
          content {
            rule_group_name = rule_group_override.value.rule_group_name
            dynamic "rule" {
              for_each = rule_group_override.value.rules
              content {
                id      = rule.key
                enabled = rule.value.enabled
                action  = rule.value.action
              }
            }
          }
        }
      }
    }
    dynamic "exclusion" {
      for_each = var.configuration.waf.exclusions
      content {
        match_variable          = exclusion.value.match_variable
        selector                = exclusion.value.selector
        selector_match_operator = exclusion.value.selector_match_operator
        excluded_rule_set {
          type    = try(local.waf_rulesets[exclusion.value.rule_set].type, null)
          version = try(local.waf_rulesets[exclusion.value.rule_set].version, null)
          rule_group {
            rule_group_name = exclusion.value.rule_group_name
            excluded_rules  = exclusion.value.rule_ids
          }
        }
      }
    }
  }
}

resource "azurerm_application_gateway" "this" {
  # checkov:skip=CKV_AZURE_217: Explicit bootstrap has one targetless HTTP listener behind mandatory Prevention/BootstrapBlockAll. This source check ignores mode, empty pool and WAF conditions. CI asserts the full block condition and rejects non-redirect HTTP in every normal-mode plan; see README security scan coverage.
  # checkov:skip=CKV_AZURE_218: The scanner cannot resolve the required configuration object's nested TLS default. Validation permits only the 2022 TLS 1.2+ policies; CI rejects legacy policies and checks evaluated mock/native plans. See README security scan coverage.
  name                = local.name
  location            = var.location
  resource_group_name = var.resource_group_name
  zones               = var.configuration.availability_zones
  http2_enabled       = var.configuration.http2_enabled
  firewall_policy_id  = azurerm_web_application_firewall_policy.this.id
  # Associates the policy even if it differs from legacy inline WAF Config.
  # It does NOT override listener/path policies; this module exposes neither.
  force_firewall_policy_association = true
  tags                              = local.tags

  sku {
    name = "WAF_v2"
    tier = "WAF_v2"
  }
  autoscale_configuration {
    min_capacity = var.configuration.autoscale.min_capacity
    max_capacity = var.configuration.autoscale.max_capacity
  }
  ssl_policy {
    policy_type = "Predefined"
    policy_name = var.configuration.tls_policy_name
  }
  identity {
    type         = "UserAssigned"
    identity_ids = [var.identity_id]
  }
  gateway_ip_configuration {
    name      = "gateway"
    subnet_id = var.configuration.subnet_id
  }
  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = local.public_ip_id
  }
  dynamic "frontend_ip_configuration" {
    for_each = var.configuration.private_frontend_ip == null ? [] : [var.configuration.private_frontend_ip]
    content {
      name                          = "private"
      subnet_id                     = var.configuration.subnet_id
      private_ip_address_allocation = "Static"
      private_ip_address            = frontend_ip_configuration.value
    }
  }
  dynamic "frontend_port" {
    for_each = local.frontend_ports
    content {
      name = format("port-%s", frontend_port.value)
      port = tonumber(frontend_port.value)
    }
  }
  dynamic "ssl_certificate" {
    for_each = var.configuration.certificates
    content {
      name                = ssl_certificate.key
      key_vault_secret_id = ssl_certificate.value
    }
  }
  dynamic "trusted_root_certificate" {
    for_each = var.configuration.trusted_root_certificates
    content {
      name = trusted_root_certificate.key
      data = trusted_root_certificate.value
    }
  }
  # Azure requires a listener, pool, settings and route even before application
  # certificates exist. Keep these nested objects on the definitive gateway.
  # The empty pool and Prevention BlockAll rule make this a closed bootstrap,
  # never an HTTP application publishing option.
  dynamic "backend_address_pool" {
    for_each = var.configuration.bootstrap_mode ? [true] : []
    content {
      name = "bootstrap-empty"
    }
  }
  dynamic "backend_http_settings" {
    for_each = var.configuration.bootstrap_mode ? [true] : []
    content {
      name                  = "bootstrap-http"
      port                  = 80
      protocol              = "Http"
      cookie_based_affinity = "Disabled"
      request_timeout       = 30
    }
  }
  dynamic "http_listener" {
    for_each = var.configuration.bootstrap_mode ? [true] : []
    content {
      name                           = "bootstrap-http"
      protocol                       = "Http"
      frontend_ip_configuration_name = "public"
      frontend_port_name             = "port-80"
    }
  }
  dynamic "request_routing_rule" {
    for_each = var.configuration.bootstrap_mode ? [true] : []
    content {
      name                       = "bootstrap-only"
      priority                   = 20000
      rule_type                  = "Basic"
      http_listener_name         = "bootstrap-http"
      backend_address_pool_name  = "bootstrap-empty"
      backend_http_settings_name = "bootstrap-http"
    }
  }
  dynamic "backend_address_pool" {
    for_each = var.configuration.backend_pools
    content {
      name         = backend_address_pool.key
      ip_addresses = backend_address_pool.value.ip_addresses
      fqdns        = backend_address_pool.value.fqdns
    }
  }
  dynamic "backend_http_settings" {
    for_each = var.configuration.backend_settings
    content {
      name                                 = backend_http_settings.key
      port                                 = backend_http_settings.value.port
      protocol                             = "Https"
      probe_name                           = backend_http_settings.value.probe_key
      host_name                            = backend_http_settings.value.host_name
      pick_host_name_from_backend_address  = backend_http_settings.value.pick_host_name_from_backend_address
      sni_name                             = backend_http_settings.value.sni_name
      certificate_chain_validation_enabled = true
      sni_validation_enabled               = true
      trusted_root_certificate_names       = backend_http_settings.value.trusted_root_certificate_keys
      request_timeout                      = backend_http_settings.value.request_timeout
      cookie_based_affinity                = backend_http_settings.value.cookie_based_affinity
      path                                 = backend_http_settings.value.path
    }
  }
  dynamic "probe" {
    for_each = var.configuration.probes
    content {
      name                                      = probe.key
      protocol                                  = "Https"
      path                                      = probe.value.path
      host                                      = probe.value.host
      pick_host_name_from_backend_http_settings = probe.value.pick_host_name_from_backend_http_settings
      port                                      = probe.value.port
      interval                                  = probe.value.interval
      timeout                                   = probe.value.timeout
      unhealthy_threshold                       = probe.value.unhealthy_threshold
      match { status_code = probe.value.status_codes }
    }
  }
  dynamic "http_listener" {
    for_each = var.configuration.listeners
    content {
      name                           = http_listener.key
      protocol                       = "Https"
      frontend_ip_configuration_name = http_listener.value.frontend
      frontend_port_name             = format("port-%s", http_listener.value.port)
      host_names                     = http_listener.value.host_names
      require_sni                    = true
      ssl_certificate_name           = http_listener.value.certificate_key
    }
  }
  dynamic "http_listener" {
    for_each = var.configuration.http_redirects
    iterator = redirect
    content {
      name                           = format("redirect-%s", redirect.key)
      protocol                       = "Http"
      frontend_ip_configuration_name = redirect.value.frontend
      frontend_port_name             = format("port-%s", redirect.value.port)
      host_names                     = try(var.configuration.listeners[redirect.value.target_listener_key].host_names, [])
    }
  }
  dynamic "redirect_configuration" {
    for_each = var.configuration.http_redirects
    content {
      name                 = format("redirect-%s", redirect_configuration.key)
      redirect_type        = "Permanent"
      target_listener_name = redirect_configuration.value.target_listener_key
      include_path         = true
      include_query_string = true
    }
  }
  dynamic "request_routing_rule" {
    for_each = var.configuration.routing_rules
    content {
      name                       = request_routing_rule.key
      priority                   = request_routing_rule.value.priority
      rule_type                  = "Basic"
      http_listener_name         = request_routing_rule.value.listener_key
      backend_address_pool_name  = request_routing_rule.value.backend_pool_key
      backend_http_settings_name = request_routing_rule.value.backend_settings_key
    }
  }
  dynamic "request_routing_rule" {
    for_each = var.configuration.http_redirects
    iterator = redirect
    content {
      name                        = format("redirect-%s", redirect.key)
      priority                    = redirect.value.priority
      rule_type                   = "Basic"
      http_listener_name          = format("redirect-%s", redirect.key)
      redirect_configuration_name = format("redirect-%s", redirect.key)
    }
  }
  lifecycle {
    prevent_destroy = true
    # All publication and policy fields remain managed by Terraform.
  }
  # Validate the actual external IP before the frontend can be written.
  # No data instance exists for the historical internally owned IP.
  depends_on = [data.azurerm_public_ip.existing]
}

module "diagnostics" {
  source = "../DiagnosticSettings"
  diagnostic_settings = var.diagnostics == null ? {} : {
    gateway = {
      name                           = var.diagnostics.name
      target_resource_id             = azurerm_application_gateway.this.id
      log_analytics_workspace_id     = var.diagnostics.log_analytics_workspace_id
      log_analytics_destination_type = "Dedicated"
      logs                           = ["ApplicationGatewayAccessLog", "ApplicationGatewayFirewallLog"]
      metrics                        = ["AllMetrics"]
    }
  }
}

module "lock" {
  source = "../ResourceLock"
  locks = var.configuration.lock == null ? {} : {
    gateway = {
      name       = var.configuration.lock.name
      lock_level = var.configuration.lock.kind
      scope      = azurerm_application_gateway.this.id
    }
  }
}
