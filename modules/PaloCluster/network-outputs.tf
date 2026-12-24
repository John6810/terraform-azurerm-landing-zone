# Only NIC identifiers/configuration names; never return raw NIC/VM objects or
# password/bootstrap fields through these facade-composition outputs.
output "mgmt_nic_ids" {
  description = "Management NIC IDs keyed by the stable firewalls map keys."
  value       = { for k, nic in azurerm_network_interface.mgmt : k => nic.id }
}
output "untrust_nic_ids" {
  description = "Untrust NIC IDs keyed by the stable firewalls map keys."
  value       = { for k, nic in azurerm_network_interface.untrust : k => nic.id }
}
output "trust_nic_ids" {
  description = "Trust NIC IDs keyed by the stable firewalls map keys."
  value       = { for k, nic in azurerm_network_interface.trust : k => nic.id }
}
output "mgmt_ip_configuration_names" {
  description = "Management NIC primary IP configuration names, keyed by firewall."
  value       = { for k, nic in azurerm_network_interface.mgmt : k => nic.ip_configuration[0].name }
}
output "untrust_ip_configuration_names" {
  description = "Untrust NIC primary IP configuration names, keyed by firewall."
  value       = { for k, nic in azurerm_network_interface.untrust : k => nic.ip_configuration[0].name }
}
output "trust_ip_configuration_names" {
  description = "Trust NIC primary IP configuration names, keyed by firewall."
  value       = { for k, nic in azurerm_network_interface.trust : k => nic.ip_configuration[0].name }
}
output "external_public_ip_id" {
  description = "Public facade PIP ID, or null when disabled."
  value       = try(azurerm_public_ip.untrust[0].id, null)
}
output "external_public_ip_address" {
  description = "Public facade IP address, or null when disabled. No service is mapped unless rules are supplied."
  value       = try(azurerm_public_ip.untrust[0].ip_address, null)
}
output "external_load_balancer_id" {
  description = "Public facade load balancer ID, or null when disabled."
  value       = try(azurerm_lb.untrust[0].id, null)
}
output "external_backend_pool_id" {
  description = "Public facade backend pool ID, or null when disabled."
  value       = try(azurerm_lb_backend_address_pool.untrust[0].id, null)
}
output "external_load_balancer_rule_ids" {
  description = "Explicit public rule IDs keyed by rule names; empty when disabled or no rules configured."
  value       = { for k, rule in azurerm_lb_rule.untrust : k => rule.id }
}
