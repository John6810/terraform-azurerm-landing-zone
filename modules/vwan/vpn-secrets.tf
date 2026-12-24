# Only addressing metadata is declassified. The connection/link values and PSKs
# stay sensitive. Link indexes preserve the existing ordered vpn_links contract;
# JSON tuple keys avoid collisions between connection names and link indexes.
locals {
  vpn_connection_keys = toset(nonsensitive(keys(var.vpn_connections)))
  vpn_secret_link_keys = nonsensitive(toset(flatten([
    for connection_key in local.vpn_connection_keys : [
      for link_index, link in var.vpn_connections[connection_key].vpn_links :
      jsonencode([connection_key, link_index])
      if link.shared_key_key_vault_secret != null
    ]
  ])))
  vpn_secret_references = {
    for key in local.vpn_secret_link_keys : key => var.vpn_connections[jsondecode(key)[0]].vpn_links[jsondecode(key)[1]].shared_key_key_vault_secret
  }
}

# Read only the explicitly selected version, using the existing AzureRM identity.
# No latest-version lookup, secret listing or secret write belongs in this path.
data "azurerm_key_vault_secret" "vpn_shared_keys" {
  for_each = local.vpn_secret_link_keys

  key_vault_id = local.vpn_secret_references[each.key].key_vault_id
  name         = local.vpn_secret_references[each.key].name
  version      = local.vpn_secret_references[each.key].version

  lifecycle {
    postcondition {
      condition     = try(length(self.value) >= 8, false)
      error_message = "The selected Key Vault secret must meet the existing VPN shared-key minimum of 8 characters."
    }
  }
}
