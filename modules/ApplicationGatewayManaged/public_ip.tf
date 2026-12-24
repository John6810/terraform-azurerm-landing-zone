# Keep this move indefinitely for callers upgrading an internally owned PIP.
# It does not transfer ownership to WafStack or adopt any external resource.
moved {
  from = azurerm_public_ip.this
  to   = azurerm_public_ip.this[0]
}

variable "existing_public_ip" {
  description = "Optional reference to an existing public IP in the gateway subscription/region. Presence selects external ownership even if id is unknown. ARM properties are checked through a read-only data source."
  type = object({
    id       = string
    sku_tier = string
  })
  default  = null
  nullable = true

  # WafStack passes the configured tier of its owned public IP. Other callers
  # supply the verified tier of their existing public IP.
  validation {
    condition     = var.existing_public_ip == null ? true : var.existing_public_ip.sku_tier == "Regional"
    error_message = "existing_public_ip.sku_tier must explicitly declare Regional; Global IPs are not supported."
  }

  validation {
    condition = var.existing_public_ip == null ? true : (
      can(regex("(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/]+/providers/Microsoft[.]Network/publicIPAddresses/[^/]+$", var.existing_public_ip.id))
    )
    error_message = "existing_public_ip.id must be a public IP ARM ID with a valid subscription UUID."
  }
  validation {
    condition = var.existing_public_ip == null ? true : try(
      lower(split("/", var.existing_public_ip.id)[2]) == lower(split("/", var.configuration.subnet_id)[2]) &&
      (var.configuration.public_ip_name == null ? true : lower(var.configuration.public_ip_name) == lower(split("/", var.existing_public_ip.id)[8])), false
    )
    error_message = "The external public IP and gateway subnet must share a subscription; configuration.public_ip_name, if set, must match the external IP name."
  }
}

locals {
  public_ip_id = var.existing_public_ip == null ? azurerm_public_ip.this[0].id : var.existing_public_ip.id
}

data "azurerm_public_ip" "existing" {
  count = var.existing_public_ip == null ? 0 : 1

  name                = split("/", var.existing_public_ip.id)[8]
  resource_group_name = split("/", var.existing_public_ip.id)[4]

  lifecycle {
    postcondition {
      condition = (
        lower(self.id) == lower(var.existing_public_ip.id) &&
        self.sku == "Standard" &&
        self.ip_version == "IPv4" && self.allocation_method == "Static" &&
        replace(lower(self.location), " ", "") == replace(lower(var.location), " ", "") &&
        length(setsubtract(var.configuration.availability_zones, toset(self.zones))) == 0
      )
      error_message = "The actual external public IP must match the requested ARM ID, be Standard/Static/IPv4 in the gateway region, and explicitly cover all gateway zones."
    }
  }
}
