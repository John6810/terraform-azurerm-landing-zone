# Gateway configuration type

## Public IP ownership inputs

These inputs are independent of the complete gateway configuration below.
The stack supplies the external reference automatically when it owns a reservation.
CI checks both types against the implementation.

```hcl
# ApplicationGatewayManaged
variable "existing_public_ip" {
  type = object({
    id       = string
    sku_tier = string
  })
  default  = null
  nullable = true
}

# WafStack
variable "public_ip" {
  type = object({
    name               = string
    availability_zones = set(string)
    tags               = optional(map(string), {})
  })
  default  = null
  nullable = true
}
```

`existing_public_ip.sku_tier` must explicitly declare `Regional`. The stack
passes its owned resource's configured tier. For a separately owned IP, verify
that value before association. The data source checks the ARM ID, SKU,
allocation method, IP version, region and zones.

## Gateway configuration (normal HTTPS or explicit closed bootstrap)

This exact type is shared by ApplicationGatewayManaged.configuration and
WafStack.gateway. The leaf requires it; the stack defaults it to null.
Validation rules are documented in the README and remain in the leaf.
bootstrap_mode defaults to false. All six application maps default to empty but
must be complete and nonempty in normal mode, and all empty in bootstrap.
Bootstrap additionally requires enabled WAF Prevention and forbids redirects,
root certificates, exclusions and rule overrides.

```hcl
variable "configuration" {
  nullable = false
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
      port                                = optional(number, 443)
      protocol                            = optional(string, "Https")
      probe_key                           = string
      host_name                           = optional(string)
      pick_host_name_from_backend_address  = optional(bool, false)
      sni_name                            = optional(string)
      certificate_chain_validation_enabled = optional(bool, true)
      sni_validation_enabled              = optional(bool, true)
      trusted_root_certificate_keys       = optional(set(string), [])
      request_timeout                     = optional(number, 30)
      cookie_based_affinity               = optional(string, "Disabled")
      path                                = optional(string)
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
      pick_host_name_from_backend_http_settings  = optional(bool, false)
      protocol                                  = optional(string, "Https")
      port                                      = optional(number)
      interval                                  = optional(number, 30)
      timeout                                   = optional(number, 30)
      unhealthy_threshold                       = optional(number, 3)
      status_codes                              = optional(list(string), ["200-399"])
    })), {})
    routing_rules = optional(map(object({
      listener_key        = string
      backend_pool_key    = string
      backend_settings_key = string
      priority            = number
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
}
```
