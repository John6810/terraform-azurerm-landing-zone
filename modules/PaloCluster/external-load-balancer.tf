variable "external_load_balancer" {
  description = "Optional public IN facade. Null creates nothing. Names and TCP probe port are explicit; rules default to empty. Owns a Standard zone-redundant static PIP and a Standard LB attached only to this call's untrust NICs. No HA ports or outbound SNAT rules."
  type = object({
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
  })
  default = null

  validation {
    condition = var.external_load_balancer == null ? true : try(
      trimspace(var.external_load_balancer.name) != "" &&
      trimspace(var.external_load_balancer.name) == var.external_load_balancer.name &&
      trimspace(var.external_load_balancer.public_ip_name) != "" &&
      trimspace(var.external_load_balancer.public_ip_name) == var.external_load_balancer.public_ip_name,
      false
    )
    error_message = "The public load balancer and public IP require explicit nonblank names without surrounding whitespace."
  }
  validation {
    condition = var.external_load_balancer == null ? true : try(
      var.external_load_balancer.probe.port >= 1 && var.external_load_balancer.probe.port <= 65535 &&
      floor(var.external_load_balancer.probe.port) == var.external_load_balancer.probe.port &&
      var.external_load_balancer.probe.interval_in_seconds >= 5 &&
      floor(var.external_load_balancer.probe.interval_in_seconds) == var.external_load_balancer.probe.interval_in_seconds &&
      var.external_load_balancer.probe.probe_threshold >= 1 && var.external_load_balancer.probe.probe_threshold <= 100 &&
      floor(var.external_load_balancer.probe.probe_threshold) == var.external_load_balancer.probe.probe_threshold,
      false
    )
    error_message = "Supply a TCP probe port 1..65535, integer interval >= 5 seconds and integer threshold 1..100."
  }
  validation {
    condition = var.external_load_balancer == null ? true : alltrue([
      for name, rule in var.external_load_balancer.rules : try(
        can(regex("^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$", name)) &&
        contains(["Tcp", "Udp"], rule.protocol) &&
        rule.frontend_port >= 1 && rule.frontend_port <= 65534 && floor(rule.frontend_port) == rule.frontend_port &&
        rule.backend_port >= 1 && rule.backend_port <= 65535 && floor(rule.backend_port) == rule.backend_port,
        false
      )
    ])
    error_message = "Public rules require valid names, Tcp/Udp, integer frontend ports 1..65534 and backend ports 1..65535. All/port 0 (HA ports) is forbidden."
  }
  validation {
    condition = var.external_load_balancer == null ? true : try(
      length(distinct([for rule in var.external_load_balancer.rules : "${rule.protocol}:${rule.frontend_port}"])) == length(var.external_load_balancer.rules),
      false
    )
    error_message = "Each public frontend protocol/port pair must be unique."
  }
}

resource "azurerm_public_ip" "untrust" {
  count = var.external_load_balancer != null ? 1 : 0

  name                = var.external_load_balancer.public_ip_name
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = local.common_tags
}

resource "azurerm_lb" "untrust" {
  count = var.external_load_balancer != null ? 1 : 0

  name                = var.external_load_balancer.name
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "frontend"
    public_ip_address_id = azurerm_public_ip.untrust[0].id
  }

  tags = local.common_tags
}

resource "azurerm_lb_backend_address_pool" "untrust" {
  count = var.external_load_balancer != null ? 1 : 0

  name            = "backend-pool"
  loadbalancer_id = azurerm_lb.untrust[0].id
}

resource "azurerm_network_interface_backend_address_pool_association" "untrust" {
  for_each = var.external_load_balancer != null ? var.firewalls : {}

  network_interface_id    = azurerm_network_interface.untrust[each.key].id
  ip_configuration_name   = "ipconfig-untrust"
  backend_address_pool_id = azurerm_lb_backend_address_pool.untrust[0].id
}

resource "azurerm_lb_probe" "untrust" {
  count = var.external_load_balancer != null ? 1 : 0

  name                = "probe-Tcp-${var.external_load_balancer.probe.port}"
  loadbalancer_id     = azurerm_lb.untrust[0].id
  protocol            = "Tcp"
  port                = var.external_load_balancer.probe.port
  interval_in_seconds = var.external_load_balancer.probe.interval_in_seconds
  probe_threshold     = var.external_load_balancer.probe.probe_threshold
}

resource "azurerm_lb_rule" "untrust" {
  for_each = var.external_load_balancer != null ? var.external_load_balancer.rules : {}

  name                           = each.key
  loadbalancer_id                = azurerm_lb.untrust[0].id
  protocol                       = each.value.protocol
  frontend_port                  = each.value.frontend_port
  backend_port                   = each.value.backend_port
  frontend_ip_configuration_name = "frontend"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.untrust[0].id]
  probe_id                       = azurerm_lb_probe.untrust[0].id
  floating_ip_enabled            = false
  disable_outbound_snat          = true
}
