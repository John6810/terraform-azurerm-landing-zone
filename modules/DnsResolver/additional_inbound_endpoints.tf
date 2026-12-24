# Additional endpoints coexist with the historical singleton inbound. Map keys
# are stable Terraform addresses; Azure names and subnets are caller supplied.
resource "azurerm_private_dns_resolver_inbound_endpoint" "additional" {
  for_each = var.additional_inbound_endpoints

  name                    = each.value.name
  private_dns_resolver_id = azurerm_private_dns_resolver.this.id
  location                = var.location
  tags                    = local.common_tags

  ip_configurations {
    private_ip_allocation_method = "Static"
    private_ip_address           = each.value.private_ip_address
    subnet_id                    = each.value.subnet_id
  }
}
