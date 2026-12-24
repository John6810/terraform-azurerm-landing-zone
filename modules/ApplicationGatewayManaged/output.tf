output "id" {
  description = "Application Gateway ARM ID."
  value       = azurerm_application_gateway.this.id
}
output "name" {
  description = "Application Gateway name."
  value       = azurerm_application_gateway.this.name
}
output "waf_policy_id" {
  description = "Global WAF policy ARM ID."
  value       = azurerm_web_application_firewall_policy.this.id
}
output "public_ip_id" {
  description = "Standard static public IP ARM ID."
  value       = local.public_ip_id
}
output "public_ip_address" {
  description = "Public listener IP address."
  value       = var.existing_public_ip == null ? azurerm_public_ip.this[0].ip_address : data.azurerm_public_ip.existing[0].ip_address
}
output "private_ip_address" {
  description = "Configured private frontend address, or null."
  value       = var.configuration.private_frontend_ip
}
