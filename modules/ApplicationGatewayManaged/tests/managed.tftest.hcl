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
  configuration        = jsondecode(file("tests/fixtures/gateway.json")).configuration
}

run "complete_gateway" {
  command = plan
  assert {
    condition = (
      azurerm_application_gateway.this.sku[0].name == "WAF_v2" &&
      azurerm_public_ip.this[0].sku == "Standard" && azurerm_public_ip.this[0].allocation_method == "Static" &&
      azurerm_public_ip.this[0].zones == toset(["1", "2", "3"]) &&
      one(azurerm_application_gateway.this.http_listener).protocol == "Https" &&
      one(azurerm_application_gateway.this.backend_http_settings).protocol == "Https" &&
      one(azurerm_application_gateway.this.backend_http_settings).certificate_chain_validation_enabled &&
      one(azurerm_application_gateway.this.backend_http_settings).sni_validation_enabled &&
      one(azurerm_application_gateway.this.backend_http_settings).sni_name == "web.example.invalid" &&
      azurerm_web_application_firewall_policy.this.policy_settings[0].mode == "Prevention" &&
      alltrue([for s in azurerm_web_application_firewall_policy.this.managed_rules[0].managed_rule_set :
        s.type == "Microsoft_DefaultRuleSet" ? s.version == "2.2" : s.version == "1.1"
      ])
    )
    error_message = "The complete default gateway must use public WAF_v2, HTTPS, backend TLS validation and DRS 2.2/Bot 1.1."
  }
}
run "private_frontend_redirect_roots_diagnostics" {
  command = plan
  variables {
    configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, {
      private_frontend_ip       = "10.20.1.10"
      listeners                 = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration.listeners, { private = { certificate_key = "web", host_names = ["private.example.invalid"], frontend = "private" } })
      routing_rules             = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration.routing_rules, { private = { listener_key = "private", backend_pool_key = "web", backend_settings_key = "web", priority = 150 } })
      http_redirects            = { web = { target_listener_key = "web", priority = 200 } }
      trusted_root_certificates = { internal = filebase64("tests/fixtures/public-root.cer") }
      backend_settings          = { web = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration.backend_settings.web, { trusted_root_certificate_keys = ["internal"] }) }
    })
    diagnostics = { log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-monitor/providers/Microsoft.OperationalInsights/workspaces/law-example" }
  }
  assert {
    condition = (
      length(azurerm_application_gateway.this.frontend_ip_configuration) == 2 &&
      length(azurerm_application_gateway.this.trusted_root_certificate) == 1 &&
      one(azurerm_application_gateway.this.redirect_configuration).redirect_type == "Permanent" &&
      one([for r in azurerm_application_gateway.this.request_routing_rule : r if r.name == "redirect-web"]).backend_address_pool_name == null
    )
    error_message = "Optional private frontend/CA root must compose with HTTP-to-HTTPS redirection, never direct HTTP backend routing."
  }
}
run "tracked_publication_changes" {
  command = plan
  variables {
    configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, {
      certificates     = { web = "https://kv-example-waf.vault.azure.net/secrets/web-renewed" }
      backend_pools    = { web = { ip_addresses = ["10.20.3.28"] } }
      backend_settings = { web = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration.backend_settings.web, { port = 8443 }) }
      listeners        = { web = { certificate_key = "web", host_names = ["updated.example.invalid"] } }
      probes           = { web = { path = "/healthz", host = "web.example.invalid" } }
      routing_rules    = { web = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration.routing_rules.web, { priority = 101 }) }
    })
  }
}
run "targeted_waf_tuning" {
  command = plan
  variables {
    configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, {
      waf = {
        rule_overrides = { request = { rule_group_name = "PROTOCOL-ENFORCEMENT", rules = { "920300" = { action = "Log" } } } }
        exclusions     = { trace = { match_variable = "RequestHeaderNames", selector = "x-example-trace", rule_group_name = "PROTOCOL-ENFORCEMENT", rule_ids = ["920300"] } }
      }
    })
  }
  assert {
    condition = (
      length(azurerm_web_application_firewall_policy.this.managed_rules[0].exclusion) == 1 &&
      azurerm_web_application_firewall_policy.this.policy_settings[0].enabled
    )
    error_message = "Targeted tuning must keep global WAF enabled."
  }
}
run "convention_names" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { name = null, public_ip_name = null, waf_policy_name = null }) }
  assert {
    condition     = azurerm_application_gateway.this.name == "agw-tst-test-weu-waf"
    error_message = "Naming must use the existing Naming module."
  }
}

run "reject_certificate_uri" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { certificates = { web = "https://kv-example-waf.vault.azure.net/certificates/web" } }) }
  expect_failures = [var.configuration]
}

run "reject_versioned_secret" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { certificates = { web = "https://kv-example-waf.vault.azure.net/secrets/web/version" } }) }
  expect_failures = [var.configuration]
}

run "reject_pfx_payload" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { certificates = { web = "PFX-is-not-an-URI" } }) }
  expect_failures = [var.configuration]
}

run "reject_null_certificate" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { certificates = { web = null } }) }
  expect_failures = [var.configuration]
}

run "reject_missing_certificate" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { certificates = {} }) }
  expect_failures = [var.configuration]
}

run "reject_broken_certificate_key" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { listeners = { web = { certificate_key = "missing", host_names = ["web.example.invalid"] } } }) }
  expect_failures = [var.configuration]
}

run "reject_broken_pool" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { routing_rules = { web = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration.routing_rules.web, { backend_pool_key = "missing" }) } }) }
  expect_failures = [var.configuration]
}

run "reject_broken_probe" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { backend_settings = { web = { probe_key = "missing" } } }) }
  expect_failures = [var.configuration]
}

run "reject_duplicate_priority" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { http_redirects = { web = { target_listener_key = "web", priority = 100 } } }) }
  expect_failures = [var.configuration]
}

run "reject_http_backend" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { backend_settings = { web = { probe_key = "web", protocol = "Http" } } }) }
  expect_failures = [var.configuration]
}

run "reject_disabled_chain_validation" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { backend_settings = { web = { probe_key = "web", certificate_chain_validation_enabled = false } } }) }
  expect_failures = [var.configuration]
}

run "reject_disabled_sni_validation" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { backend_settings = { web = { probe_key = "web", sni_validation_enabled = false } } }) }
  expect_failures = [var.configuration]
}

run "reject_waf_disabled" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { waf = { enabled = false } }) }
  expect_failures = [var.configuration]
}

run "reject_invalid_waf_mode" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { waf = { mode = "Disabled" } }) }
  expect_failures = [var.configuration]
}

run "reject_legacy_tls" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { tls_policy_name = "AppGwSslPolicy20150501" }) }
  expect_failures = [var.configuration]
}

run "reject_empty_pool" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { backend_pools = { web = {} } }) }
  expect_failures = [var.configuration]
}

run "reject_missing_private_frontend" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { listeners = { web = { certificate_key = "web", host_names = ["web.example.invalid"], frontend = "private" } } }) }
  expect_failures = [var.configuration]
}

run "reject_invalid_port" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { listeners = { web = { certificate_key = "web", host_names = ["web.example.invalid"], port = 0 } } }) }
  expect_failures = [var.configuration]
}

run "reject_invalid_name" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { listeners = { "bad name" = { certificate_key = "web", host_names = ["web.example.invalid"] } } }) }
  expect_failures = [var.configuration]
}

run "reject_global_exclusion" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { waf = { exclusions = { all = { match_variable = "RequestHeaderNames", selector = "x-example", rule_group_name = "PROTOCOL-ENFORCEMENT", rule_ids = [] } } } }) }
  expect_failures = [var.configuration]
}

run "reject_empty_override_group" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { waf = { rule_overrides = { all = { rule_group_name = "PROTOCOL-ENFORCEMENT", rules = {} } } } }) }
  expect_failures = [var.configuration]
}

run "reject_invalid_backend_fqdn" {
  command = plan
  variables { configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { backend_pools = { web = { fqdns = ["bad..example.invalid"] } } }) }
  expect_failures = [var.configuration]
}
run "reject_duplicate_http_listener" {
  command = plan
  variables {
    configuration = merge(jsondecode(file("tests/fixtures/gateway.json")).configuration, { http_redirects = {
      first     = { target_listener_key = "web", priority = 200 }
      duplicate = { target_listener_key = "web", priority = 201 }
    } })
  }
  expect_failures = [var.configuration]
}
