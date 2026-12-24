# All resource IDs remain unknown at plan time. Only local identity metadata
# and the time anchor are mocked to deterministic values.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      client_id       = "00000000-0000-0000-0000-000000000003"
    }
  }
}
mock_provider "time" {
  mock_resource "time_static" {
    override_during = plan
    defaults        = { id = "2026-10-23T00:00:00Z", rfc3339 = "2026-10-23T00:00:00Z" }
  }
}
mock_provider "random" {}

variables {
  subscription_acronym = jsondecode(file("tests/fixtures/gateway.json")).subscription_acronym
  environment          = jsondecode(file("tests/fixtures/gateway.json")).environment
  region_code          = jsondecode(file("tests/fixtures/gateway.json")).region_code
  workload             = jsondecode(file("tests/fixtures/gateway.json")).workload
  location             = jsondecode(file("tests/fixtures/gateway.json")).location
  resource_group_name  = jsondecode(file("tests/fixtures/gateway.json")).resource_group_name
  tags                 = jsondecode(file("tests/fixtures/gateway.json")).tags
  identity_id          = jsondecode(file("tests/fixtures/gateway.json")).identity_id
  configuration        = jsondecode(file("tests/fixtures/bootstrap.json")).configuration
}

run "closed_bootstrap" {
  command = plan
  assert {
    condition = (
      azurerm_application_gateway.this.sku[0].name == "WAF_v2" &&
      azurerm_application_gateway.this.http2_enabled &&
      azurerm_application_gateway.this.zones == toset(["1", "2", "3"]) &&
      azurerm_application_gateway.this.autoscale_configuration[0].min_capacity == 0 &&
      azurerm_application_gateway.this.autoscale_configuration[0].max_capacity == 2 &&
      azurerm_application_gateway.this.identity[0].identity_ids == toset([var.identity_id]) &&
      azurerm_application_gateway.this.ssl_policy[0].policy_name == "AppGwSslPolicy20220101S" &&
      one(azurerm_application_gateway.this.frontend_port).port == 80 &&
      one(azurerm_application_gateway.this.http_listener).name == "bootstrap-http" &&
      one(azurerm_application_gateway.this.http_listener).protocol == "Http" &&
      one(azurerm_application_gateway.this.http_listener).frontend_ip_configuration_name == "public" &&
      one(azurerm_application_gateway.this.http_listener).frontend_port_name == "port-80" &&
      one(azurerm_application_gateway.this.http_listener).ssl_certificate_name == null &&
      one(azurerm_application_gateway.this.http_listener).require_sni != true &&
      try(length(one(azurerm_application_gateway.this.http_listener).host_names), 0) == 0 &&
      one(azurerm_application_gateway.this.http_listener).host_name == null &&
      one(azurerm_application_gateway.this.backend_address_pool).name == "bootstrap-empty" &&
      try(length(one(azurerm_application_gateway.this.backend_address_pool).ip_addresses), 0) == 0 &&
      try(length(one(azurerm_application_gateway.this.backend_address_pool).fqdns), 0) == 0 &&
      one(azurerm_application_gateway.this.backend_http_settings).name == "bootstrap-http" &&
      one(azurerm_application_gateway.this.backend_http_settings).protocol == "Http" &&
      one(azurerm_application_gateway.this.backend_http_settings).port == 80 &&
      one(azurerm_application_gateway.this.backend_http_settings).cookie_based_affinity == "Disabled" &&
      one(azurerm_application_gateway.this.backend_http_settings).probe_name == null &&
      one(azurerm_application_gateway.this.backend_http_settings).sni_name == null &&
      one(azurerm_application_gateway.this.backend_http_settings).host_name == null &&
      try(length(one(azurerm_application_gateway.this.backend_http_settings).trusted_root_certificate_names), 0) == 0 &&
      one(azurerm_application_gateway.this.request_routing_rule).name == "bootstrap-only" &&
      one(azurerm_application_gateway.this.request_routing_rule).priority == 20000 &&
      one(azurerm_application_gateway.this.request_routing_rule).rule_type == "Basic" &&
      one(azurerm_application_gateway.this.request_routing_rule).http_listener_name == "bootstrap-http" &&
      one(azurerm_application_gateway.this.request_routing_rule).backend_address_pool_name == "bootstrap-empty" &&
      one(azurerm_application_gateway.this.request_routing_rule).backend_http_settings_name == "bootstrap-http" &&
      one(azurerm_application_gateway.this.request_routing_rule).redirect_configuration_name == null &&
      length(azurerm_application_gateway.this.ssl_certificate) == 0 &&
      length(azurerm_application_gateway.this.trusted_root_certificate) == 0 &&
      length(azurerm_application_gateway.this.probe) == 0 &&
      length(azurerm_application_gateway.this.redirect_configuration) == 0
    )
    error_message = "Bootstrap must remain one closed HTTP/80 listener, empty pool, minimal HTTP settings and Basic rule without certificates, SNI, hosts, probes or redirects."
  }
  assert {
    condition = (
      azurerm_web_application_firewall_policy.this.policy_settings[0].enabled &&
      azurerm_web_application_firewall_policy.this.policy_settings[0].mode == "Prevention" &&
      one(azurerm_web_application_firewall_policy.this.custom_rules).name == "BootstrapBlockAll" &&
      one(azurerm_web_application_firewall_policy.this.custom_rules).priority == 1 &&
      one(azurerm_web_application_firewall_policy.this.custom_rules).rule_type == "MatchRule" &&
      one(azurerm_web_application_firewall_policy.this.custom_rules).action == "Block" &&
      one(azurerm_web_application_firewall_policy.this.custom_rules).enabled &&
      one(one(azurerm_web_application_firewall_policy.this.custom_rules).match_conditions).operator == "Regex" &&
      one(one(azurerm_web_application_firewall_policy.this.custom_rules).match_conditions).match_values == tolist([".*"]) &&
      !one(one(azurerm_web_application_firewall_policy.this.custom_rules).match_conditions).negation_condition &&
      one(one(one(azurerm_web_application_firewall_policy.this.custom_rules).match_conditions).match_variables).variable_name == "RequestUri" &&
      one(one(one(azurerm_web_application_firewall_policy.this.custom_rules).match_conditions).match_variables).selector == null &&
      try(length(one(one(azurerm_web_application_firewall_policy.this.custom_rules).match_conditions).transforms), 0) == 0 &&
      alltrue([for rs in azurerm_web_application_firewall_policy.this.managed_rules[0].managed_rule_set :
        rs.type == "Microsoft_DefaultRuleSet" ? rs.version == "2.2" : rs.version == "1.1"
      ])
    )
    error_message = "Bootstrap must render the exact enabled RequestUri Regex .* Block rule in Prevention, with DRS 2.2 and Bot Manager 1.1."
  }
}

run "bootstrap_null_maps" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { backend_pools = null, backend_settings = null, certificates = null, listeners = null, probes = null, routing_rules = null }) }
}

run "normal_bootstrap_false" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { bootstrap_mode = false }) }
}

run "normal_bootstrap_null" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { bootstrap_mode = null }) }
}

run "reject_bootstrap_backend_pools" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { backend_pools = jsondecode(file("tests/fixtures/gateway.json")).configuration.backend_pools }) }
  expect_failures = [var.configuration]
}

run "reject_normal_omitted_backend_pools" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/gateway.json")).configuration : k => v if k != "backend_pools" } }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_backend_settings" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { backend_settings = jsondecode(file("tests/fixtures/gateway.json")).configuration.backend_settings }) }
  expect_failures = [var.configuration]
}

run "reject_normal_omitted_backend_settings" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/gateway.json")).configuration : k => v if k != "backend_settings" } }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_certificates" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { certificates = jsondecode(file("tests/fixtures/gateway.json")).configuration.certificates }) }
  expect_failures = [var.configuration]
}

run "reject_normal_omitted_certificates" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/gateway.json")).configuration : k => v if k != "certificates" } }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_listeners" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { listeners = jsondecode(file("tests/fixtures/gateway.json")).configuration.listeners }) }
  expect_failures = [var.configuration]
}

run "reject_normal_omitted_listeners" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/gateway.json")).configuration : k => v if k != "listeners" } }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_probes" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { probes = jsondecode(file("tests/fixtures/gateway.json")).configuration.probes }) }
  expect_failures = [var.configuration]
}

run "reject_normal_omitted_probes" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/gateway.json")).configuration : k => v if k != "probes" } }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_routing_rules" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { routing_rules = jsondecode(file("tests/fixtures/gateway.json")).configuration.routing_rules }) }
  expect_failures = [var.configuration]
}

run "reject_normal_omitted_routing_rules" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/gateway.json")).configuration : k => v if k != "routing_rules" } }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_http_redirects" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { http_redirects = { web = { target_listener_key = "web", priority = 100 } } }) }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_trusted_root_certificates" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { trusted_root_certificates = { root = filebase64("tests/fixtures/public-root.cer") } }) }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_detection" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { waf = { mode = "Detection" } }) }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_disabled_waf" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { waf = { enabled = false } }) }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_overrides" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { waf = { rule_overrides = { group = { rule_group_name = "REQUEST-920-PROTOCOL-ENFORCEMENT", rules = { "920300" = { enabled = false } } } } } }) }
  expect_failures = [var.configuration]
}

run "reject_bootstrap_exclusions" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { waf = { exclusions = { cookie = { match_variable = "RequestCookieNames", selector = "session", rule_group_name = "REQUEST-920-PROTOCOL-ENFORCEMENT", rule_ids = ["920300"] } } } }) }
  expect_failures = [var.configuration]
}

run "reject_minimal_normal_false" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { bootstrap_mode = false }) }
  expect_failures = [var.configuration]
}

run "reject_minimal_normal_null" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/bootstrap.json")).configuration, { bootstrap_mode = null }) }
  expect_failures = [var.configuration]
}

run "reject_implicit_bootstrap" {
  command = plan
  variables { configuration = { for k, v in jsondecode(file("tests/fixtures/bootstrap.json")).configuration : k => v if k != "bootstrap_mode" } }
  expect_failures = [var.configuration]
}
