# Contract tests only: mocks do not establish Azure API replay semantics.
mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}

variables {
  name                = "aadds-test"
  location            = "germanywestcentral"
  resource_group_name = "test"
  domain_name         = "aadds.contoso.com"
  replica_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Network/virtualNetworks/test/subnets/test"
}
override_resource {
  target          = azurerm_active_directory_domain_service.this
  override_during = plan
  values = {
    id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test/initialReplicaSetId/11111111-1111-1111-1111-111111111111"
    resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test"
  }
}

run "composite_id_targets_domain_for_ldap_and_lock" {
  command = plan
  variables {
    lock     = { kind = "CanNotDelete", name = "existing-domain-lock" }
    security = { ldap_signing_enabled = true, ldap_channel_binding_enabled = true }
  }
  assert {
    condition     = output.id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test/initialReplicaSetId/11111111-1111-1111-1111-111111111111"
    error_message = "Keep the historical composite Terraform id output unchanged."
  }
  assert {
    condition     = output.resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test" && azapi_update_resource.ldap_security[0].resource_id == output.resource_id && module.lock.resources["this"].scope == output.resource_id
    error_message = "LDAP and the lock must both target the canonical domain ARM ID, never the replica-set suffix."
  }
  assert {
    condition     = keys(module.lock.resources) == ["this"] && module.lock.resources["this"].name == "existing-domain-lock" && module.lock.resources["this"].lock_level == "CanNotDelete"
    error_message = "Correcting the scope must preserve the lock key, name and level."
  }
}

run "composite_id_lock_without_ldap_management" {
  command = plan
  variables { lock = { kind = "CanNotDelete" } }
  assert {
    condition     = length(azapi_update_resource.ldap_security) == 0 && module.lock.resources["this"].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test"
    error_message = "The lock must use the canonical domain scope even when LDAP management is disabled."
  }
}

run "default_unmanaged" {
  command = plan
  assert {
    condition     = length(azapi_update_resource.ldap_security) == 0 && var.security.ldap_signing_enabled == null && var.security.ldap_channel_binding_enabled == null
    error_message = "Defaults must not manage LDAP settings or create an update tracker."
  }
}

run "explicit_null_unmanaged" {
  command = plan
  variables {
    security = { ldap_signing_enabled = null, ldap_channel_binding_enabled = null }
  }
  assert {
    condition     = length(azapi_update_resource.ldap_security) == 0
    error_message = "Null must leave both properties unmanaged."
  }
}

run "both_enabled" {
  command = plan
  variables {
    security = { ldap_signing_enabled = true, ldap_channel_binding_enabled = true }
  }
  assert {
    condition     = jsonencode(azapi_update_resource.ldap_security[0].body) == jsonencode({ properties = { domainSecuritySettings = { ldapSigning = "Enabled", channelBinding = "Enabled" } } })
    error_message = "Only non-null LDAP properties must be present, using the ARM Enabled/Disabled enum."
  }
  assert {
    condition     = azapi_update_resource.ldap_security[0].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test" && azapi_update_resource.ldap_security[0].type == "Microsoft.AAD/domainServices@2022-12-01"
    error_message = "Update must target the existing managed domain through the verified stable API."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.security[0].kerberos_armoring_enabled && !azurerm_active_directory_domain_service.this.security[0].ntlm_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].tls_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].kerberos_rc4_encryption_enabled && azurerm_active_directory_domain_service.this.security[0].sync_kerberos_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_ntlm_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_on_prem_passwords
    error_message = "Native hardened defaults and password sync settings must remain unchanged."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.domain_name == var.domain_name && azurerm_active_directory_domain_service.this.initial_replica_set[0].subnet_id == var.replica_subnet_id
    error_message = "Domain FQDN and replica subnet must remain unchanged."
  }
}

run "signing_only" {
  command = plan
  variables {
    security = { ldap_signing_enabled = true, ldap_channel_binding_enabled = null }
  }
  assert {
    condition     = jsonencode(azapi_update_resource.ldap_security[0].body) == jsonencode({ properties = { domainSecuritySettings = { ldapSigning = "Enabled" } } })
    error_message = "Only non-null LDAP properties must be present, using the ARM Enabled/Disabled enum."
  }
  assert {
    condition     = azapi_update_resource.ldap_security[0].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test" && azapi_update_resource.ldap_security[0].type == "Microsoft.AAD/domainServices@2022-12-01"
    error_message = "Update must target the existing managed domain through the verified stable API."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.security[0].kerberos_armoring_enabled && !azurerm_active_directory_domain_service.this.security[0].ntlm_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].tls_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].kerberos_rc4_encryption_enabled && azurerm_active_directory_domain_service.this.security[0].sync_kerberos_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_ntlm_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_on_prem_passwords
    error_message = "Native hardened defaults and password sync settings must remain unchanged."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.domain_name == var.domain_name && azurerm_active_directory_domain_service.this.initial_replica_set[0].subnet_id == var.replica_subnet_id
    error_message = "Domain FQDN and replica subnet must remain unchanged."
  }
}

run "binding_only" {
  command = plan
  variables {
    security = { ldap_signing_enabled = null, ldap_channel_binding_enabled = true }
  }
  assert {
    condition     = jsonencode(azapi_update_resource.ldap_security[0].body) == jsonencode({ properties = { domainSecuritySettings = { channelBinding = "Enabled" } } })
    error_message = "Only non-null LDAP properties must be present, using the ARM Enabled/Disabled enum."
  }
  assert {
    condition     = azapi_update_resource.ldap_security[0].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test" && azapi_update_resource.ldap_security[0].type == "Microsoft.AAD/domainServices@2022-12-01"
    error_message = "Update must target the existing managed domain through the verified stable API."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.security[0].kerberos_armoring_enabled && !azurerm_active_directory_domain_service.this.security[0].ntlm_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].tls_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].kerberos_rc4_encryption_enabled && azurerm_active_directory_domain_service.this.security[0].sync_kerberos_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_ntlm_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_on_prem_passwords
    error_message = "Native hardened defaults and password sync settings must remain unchanged."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.domain_name == var.domain_name && azurerm_active_directory_domain_service.this.initial_replica_set[0].subnet_id == var.replica_subnet_id
    error_message = "Domain FQDN and replica subnet must remain unchanged."
  }
}

run "both_disabled" {
  command = plan
  variables {
    security = { ldap_signing_enabled = false, ldap_channel_binding_enabled = false }
  }
  assert {
    condition     = jsonencode(azapi_update_resource.ldap_security[0].body) == jsonencode({ properties = { domainSecuritySettings = { ldapSigning = "Disabled", channelBinding = "Disabled" } } })
    error_message = "Only non-null LDAP properties must be present, using the ARM Enabled/Disabled enum."
  }
  assert {
    condition     = azapi_update_resource.ldap_security[0].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.AAD/domainServices/aadds-test" && azapi_update_resource.ldap_security[0].type == "Microsoft.AAD/domainServices@2022-12-01"
    error_message = "Update must target the existing managed domain through the verified stable API."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.security[0].kerberos_armoring_enabled && !azurerm_active_directory_domain_service.this.security[0].ntlm_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].tls_v1_enabled && !azurerm_active_directory_domain_service.this.security[0].kerberos_rc4_encryption_enabled && azurerm_active_directory_domain_service.this.security[0].sync_kerberos_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_ntlm_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_on_prem_passwords
    error_message = "Native hardened defaults and password sync settings must remain unchanged."
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.domain_name == var.domain_name && azurerm_active_directory_domain_service.this.initial_replica_set[0].subnet_id == var.replica_subnet_id
    error_message = "Domain FQDN and replica subnet must remain unchanged."
  }
}

run "custom_sync_preserved" {
  command = plan
  variables {
    security = { ldap_signing_enabled = true, sync_ntlm_passwords = true, sync_on_prem_passwords = true, sync_kerberos_passwords = false }
  }
  assert {
    condition     = azurerm_active_directory_domain_service.this.security[0].sync_ntlm_passwords && azurerm_active_directory_domain_service.this.security[0].sync_on_prem_passwords && !azurerm_active_directory_domain_service.this.security[0].sync_kerberos_passwords
    error_message = "Opting in to signing must preserve explicit native sync settings."
  }
}
