# Source selection uses references only, never the secret's contents. A failed
# read or postcondition stops the plan; it must not remove the LDAPS block.
data "azurerm_key_vault_secret" "secure_ldap" {
  count = var.secure_ldap_key_vault != null ? 1 : 0

  key_vault_id = var.secure_ldap_key_vault.key_vault_id
  name         = var.secure_ldap_key_vault.secret_name
  version      = var.secure_ldap_key_vault.secret_version

  lifecycle {
    postcondition {
      # try is restricted to a boolean validation result. No fallback secret
      # or null LDAPS configuration is produced. Validate base64 syntax without
      # decoding binary PKCS#12 bytes as Terraform UTF-8 text.
      condition = try(
        can(keys(jsondecode(self.value))) &&
        substr(jsonencode(jsondecode(self.value).pfx_certificate), 0, 1) == "\"" &&
        substr(jsonencode(jsondecode(self.value).pfx_certificate_password), 0, 1) == "\"" &&
        length(replace(replace(jsondecode(self.value).pfx_certificate, "\r", ""), "\n", "")) > 0 &&
        can(regex("^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$", replace(replace(jsondecode(self.value).pfx_certificate, "\r", ""), "\n", ""))) &&
        length(trimspace(jsondecode(self.value).pfx_certificate_password)) > 0,
        false
      )
      error_message = "The selected LDAPS secret must be a JSON object with nonempty string pfx_certificate and pfx_certificate_password fields; pfx_certificate must use standard base64."
    }
  }
}

locals {
  # Decode only the successful, validated read; sensitivity is preserved even
  # when values are unknown until apply. No secret-bearing output is exposed.
  secure_ldap_key_vault_payload = var.secure_ldap_key_vault == null ? null : sensitive(jsondecode(data.azurerm_key_vault_secret.secure_ldap[0].value))
  secure_ldap_configuration = var.secure_ldap_key_vault == null ? var.secure_ldap : {
    enabled                  = var.secure_ldap_key_vault.enabled
    external_access_enabled  = var.secure_ldap_key_vault.external_access_enabled
    pfx_certificate          = local.secure_ldap_key_vault_payload.pfx_certificate
    pfx_certificate_password = local.secure_ldap_key_vault_payload.pfx_certificate_password
  }
}
