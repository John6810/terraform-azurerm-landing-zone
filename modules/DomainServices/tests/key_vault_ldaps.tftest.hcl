# Only non-certificate synthetic bytes and public-label hashes are used here.
# No PFX, key or real password is loaded, generated, logged or output.
mock_provider "azurerm" {
  mock_resource "azurerm_active_directory_domain_service" {
    defaults = {
      id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-domain/providers/Microsoft.AAD/domainServices/aadds-fixture/initialReplicaSetId/00000000-0000-0000-0000-000000000001"
      resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-domain/providers/Microsoft.AAD/domainServices/aadds-fixture"
    }
  }
  mock_data "azurerm_key_vault_secret" {
    defaults = {
      value = "{\"pfx_certificate\":\"c3ludGhldGljLW5vdC1hLWNlcnRpZmljYXRlLXYx\",\"pfx_certificate_password\":\"86348539bbcd763d521e2c27d33f032327320f46e875cc3ef457765d63ed4ecf\"}"
    }
  }
}
mock_provider "azapi" {}
mock_provider "time" {
  mock_resource "time_static" {
    defaults = { id = "2026-10-23T00:00:00Z", rfc3339 = "2026-10-23T00:00:00Z" }
  }
}

variables {
  name                = "aadds-fixture"
  location            = "germanywestcentral"
  resource_group_name = "rg-fixture-domain"
  domain_name         = "aadds.example.test"
  replica_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-domain/providers/Microsoft.Network/virtualNetworks/vnet-fixture/subnets/domain"
  lock                = { kind = "CanNotDelete", name = "fixture-domain-lock" }
}

run "absent_key_vault_source" {
  command = plan
  assert {
    condition     = length(data.azurerm_key_vault_secret.secure_ldap) == 0 && length(azurerm_active_directory_domain_service.this.secure_ldap) == 0
    error_message = "The default must preserve the existing plan without a secret read or LDAPS block."
  }
}

run "null_key_vault_source" {
  command = plan
  variables { secure_ldap_key_vault = null }
  assert {
    condition     = length(data.azurerm_key_vault_secret.secure_ldap) == 0 && length(azurerm_active_directory_domain_service.this.secure_ldap) == 0
    error_message = "Explicit null must preserve the absent-source behavior."
  }
}

run "direct_source_compatible" {
  command = plan
  variables {
    secure_ldap = {
      pfx_certificate          = base64encode("synthetic-not-a-certificate-v1")
      pfx_certificate_password = sha256("public synthetic test label v1")
    }
  }
  assert {
    condition = (
      length(data.azurerm_key_vault_secret.secure_ldap) == 0 &&
      azurerm_active_directory_domain_service.this.secure_ldap[0].enabled &&
      !azurerm_active_directory_domain_service.this.secure_ldap[0].external_access_enabled &&
      azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate == var.secure_ldap.pfx_certificate &&
      azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate_password == var.secure_ldap.pfx_certificate_password
    )
    error_message = "The sensitive direct source and private defaults must be passed through unchanged."
  }
}

run "versioned_key_vault_source" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }
  }
  assert {
    condition = (
      length(data.azurerm_key_vault_secret.secure_ldap) == 1 &&
      data.azurerm_key_vault_secret.secure_ldap[0].name == var.secure_ldap_key_vault.secret_name &&
      data.azurerm_key_vault_secret.secure_ldap[0].key_vault_id == var.secure_ldap_key_vault.key_vault_id &&
      data.azurerm_key_vault_secret.secure_ldap[0].version == var.secure_ldap_key_vault.secret_version &&
      azurerm_active_directory_domain_service.this.secure_ldap[0].enabled &&
      !azurerm_active_directory_domain_service.this.secure_ldap[0].external_access_enabled &&
      azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate == jsondecode(data.azurerm_key_vault_secret.secure_ldap[0].value).pfx_certificate &&
      azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate_password == jsondecode(data.azurerm_key_vault_secret.secure_ldap[0].value).pfx_certificate_password
    )
    error_message = "The requested immutable secret version must configure private LDAPS on the existing domain."
  }
  assert {
    condition = (
      issensitive(data.azurerm_key_vault_secret.secure_ldap[0].value) &&
      issensitive(local.secure_ldap_key_vault_payload) &&
      issensitive(azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate) &&
      issensitive(azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate_password)
    )
    error_message = "Secret values and their decoded certificate/password must remain sensitive."
  }
  assert {
    condition = (
      azurerm_active_directory_domain_service.this.name == var.name &&
      azurerm_active_directory_domain_service.this.initial_replica_set[0].subnet_id == var.replica_subnet_id &&
      azurerm_active_directory_domain_service.this.security[0].kerberos_armoring_enabled &&
      !azurerm_active_directory_domain_service.this.security[0].ntlm_v1_enabled &&
      !azurerm_active_directory_domain_service.this.security[0].tls_v1_enabled &&
      !azurerm_active_directory_domain_service.this.security[0].kerberos_rc4_encryption_enabled &&
      length(azapi_update_resource.ldap_security) == 0
    )
    error_message = "Key Vault source selection must not alter the domain, replica subnet or security settings."
  }
}


run "binary_base64_is_not_utf8" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"/wCA\",\"pfx_certificate_password\":\"f04b6c1eb4c9310424bc01d0bf8f1212e6a76b291674e2b9c9e273513b447168\"}" }
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.secure_ldap[0].pfx_certificate == "/wCA"
    error_message = "Binary base64 must be passed through without UTF-8 decoding."
  }
}
# The three synthetic bytes above are not a PFX and are not valid UTF-8.

run "explicit_disabled_is_preserved" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name             = "ldaps-fixture"
      secret_version          = "11111111111111111111111111111111"
      enabled                 = false
      external_access_enabled = false
    }

  }
  assert {
    condition     = !azurerm_active_directory_domain_service.this.secure_ldap[0].enabled && !azurerm_active_directory_domain_service.this.secure_ldap[0].external_access_enabled
    error_message = "Explicit LDAPS disablement must not enable external access."
  }
}

run "reject_two_sources" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }
    secure_ldap = { pfx_certificate = base64encode("synthetic-direct-fixture"), pfx_certificate_password = sha256("public direct fixture label") }
  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_invalid_vault_id" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/MicrosoftxKeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_invalid_secret_name" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "invalid/name"
      secret_version = "11111111111111111111111111111111"
    }

  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_missing_version" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = null
    }

  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_empty_version" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = ""
    }

  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_latest_version" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "latest"
    }

  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_hyphenated_version" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111-1111-1111-1111-111111111111"
    }

  }
  expect_failures = [var.secure_ldap_key_vault]
}

run "reject_invalid_json" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "synthetic invalid JSON marker" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_json_array" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "[]" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_json_null" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "null" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_missing_certificate" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate_password\":\"207e1ec198add5a633c984757616305e00a5e30993994ae338bc4d97b297d6ec\"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_missing_password" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"c3ludGhldGljIGZpeHR1cmU=\"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_empty_certificate" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"\",\"pfx_certificate_password\":\"207e1ec198add5a633c984757616305e00a5e30993994ae338bc4d97b297d6ec\"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_invalid_base64" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"synthetic%invalid%base64\",\"pfx_certificate_password\":\"207e1ec198add5a633c984757616305e00a5e30993994ae338bc4d97b297d6ec\"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_empty_password" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"c3ludGhldGljIGZpeHR1cmU=\",\"pfx_certificate_password\":\"\"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_blank_password" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"c3ludGhldGljIGZpeHR1cmU=\",\"pfx_certificate_password\":\"   \"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_numeric_password" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"c3ludGhldGljIGZpeHR1cmU=\",\"pfx_certificate_password\":12345}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "reject_null_certificate" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "11111111111111111111111111111111"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":null,\"pfx_certificate_password\":\"207e1ec198add5a633c984757616305e00a5e30993994ae338bc4d97b297d6ec\"}" }
  }
  expect_failures = [data.azurerm_key_vault_secret.secure_ldap]
}

run "adopt_version_two" {
  command = plan
  variables {
    secure_ldap_key_vault = {
      key_vault_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
      secret_name    = "ldaps-fixture"
      secret_version = "22222222222222222222222222222222"
    }

  }
  override_data {
    target = data.azurerm_key_vault_secret.secure_ldap[0]
    values = { value = "{\"pfx_certificate\":\"c3ludGhldGljLW5vdC1hLWNlcnRpZmljYXRlLXYy\",\"pfx_certificate_password\":\"62692cf2f4d8e80f340be9258539090a8c1748c0da2414f4cc5bf19c72c4866b\"}" }
  }
}
