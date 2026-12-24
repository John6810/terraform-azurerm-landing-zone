resource "azurerm_key_vault_managed_hardware_security_module_key" "this" {
  for_each = var.keys

  managed_hsm_id = var.managed_hsm_id
  name           = each.value.name
  key_type       = "RSA-HSM"
  key_size       = each.value.key_size
  # Preserve the requested operations with deterministic configuration ordering.
  # AzureRM itself models key_opts as a set.
  key_opts        = sort(tolist(each.value.key_opts))
  expiration_date = each.value.expiration_date

  lifecycle {
    prevent_destroy = true
  }
}
