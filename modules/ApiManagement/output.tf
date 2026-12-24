output "id" {
  description = "ARM ID of the API Management service. Does not certify private endpoint approval or DNS reachability."
  value       = azurerm_api_management.this.id
}

output "name" {
  description = "API Management service name."
  value       = azurerm_api_management.this.name
}

output "gateway_url" {
  description = "Default HTTPS gateway URL returned by AzureRM."
  value       = azurerm_api_management.this.gateway_url
}

output "gateway_regional_url" {
  description = "Regional gateway URL returned by AzureRM."
  value       = azurerm_api_management.this.gateway_regional_url
}

output "management_api_url" {
  description = "Management API URL returned by AzureRM."
  value       = azurerm_api_management.this.management_api_url
}

output "developer_portal_url" {
  description = "Developer portal URL returned by AzureRM; availability depends on the SKU."
  value       = azurerm_api_management.this.developer_portal_url
}

output "public_ip_addresses" {
  description = "Public IPs returned by AzureRM; v2 tiers may not expose dedicated IPs."
  value       = azurerm_api_management.this.public_ip_addresses
}

output "private_ip_addresses" {
  description = "VNet-injected service IPs returned by AzureRM, not separately managed Private Endpoint IPs."
  value       = azurerm_api_management.this.private_ip_addresses
}

output "principal_id" {
  description = "System-assigned identity principal ID, or null when no system-assigned identity is configured."
  value       = var.identity == null ? null : (var.identity.type == "UserAssigned" ? null : azurerm_api_management.this.identity[0].principal_id)
}

output "tenant_id" {
  description = "System-assigned identity tenant ID, or null when no system-assigned identity is configured."
  value       = var.identity == null ? null : (var.identity.type == "UserAssigned" ? null : azurerm_api_management.this.identity[0].tenant_id)
}
