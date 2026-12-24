# AzureRM does not expose these two settings. Keep its native security fields
# out of this body: AzAPI merges selected properties into a GET response before
# writing the resource. This is not a raw, partial PUT.
locals {
  ldap_security_settings = {
    for name, enabled in {
      ldapSigning    = var.security.ldap_signing_enabled
      channelBinding = var.security.ldap_channel_binding_enabled
    } : name => (enabled ? "Enabled" : "Disabled") if enabled != null
  }
}

resource "azapi_update_resource" "ldap_security" {
  count = length(local.ldap_security_settings) > 0 ? 1 : 0

  type        = "Microsoft.AAD/domainServices@2022-12-01"
  resource_id = azurerm_active_directory_domain_service.this.resource_id
  body = {
    properties = {
      domainSecuritySettings = local.ldap_security_settings
    }
  }
  response_export_values = ["properties.domainSecuritySettings"]

  # Reassert opted-in fields after a native domain update, which can omit them
  # from its request. Replacing this update tracker never deletes the domain.
  lifecycle {
    replace_triggered_by = [azurerm_active_directory_domain_service.this]
  }
}
