# Anonymized input contracts read from AVD st-fslogix and Platform St-Hsm-Backup.
# These exercise the canonical children; they do not mock away the composition.
mock_provider "azurerm" {}
mock_provider "time" {}
mock_provider "azapi" {}
variables {
  subscription_acronym = "avd"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "fslogix"
  location             = "germanywestcentral"
  resource_group_name  = "rg-test-storage"
  subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/test/subnets/storage"
}
run "avd_fslogix_contract" {
  command = plan
  variables {
    name                          = "sttestfslogix002"
    account_tier                  = "Premium"
    account_kind                  = "FileStorage"
    account_replication_type      = "ZRS"
    public_network_access_enabled = false
    shared_access_key_enabled     = true
    network_rules                 = { default_action = "Deny", bypass = ["None"] }
    allowed_copy_scope            = "AAD"
    identity_type                 = "UserAssigned"
    customer_managed_key = {
      key_vault_key_id          = "https://test-kv.vault.azure.net/keys/cmk-test"
      user_assigned_identity_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/identity/providers/Microsoft.ManagedIdentity/userAssignedIdentities/cmk"
    }
    azure_files_authentication = { directory_type = "AADKERB", default_share_level_permission = "None" }
    file_shares                = { profiles = { name = "profiles", quota_gb = 500, access_tier = "Premium" } }
    private_endpoints          = { file = {} }
  }
  assert {
    condition     = module.storage.resource.account_kind == "FileStorage" && module.storage.resource.account_replication_type == "ZRS" && module.storage.resource.shared_access_key_enabled && output.queue_logging == null
    error_message = "AVD Premium Files and its authentication/logging defaults must not change."
  }
  assert {
    condition     = module.storage.resource.azure_files_authentication[0].directory_type == "AADKERB" && length(module.storage.resource.identity[0].identity_ids) == 1 && keys(module.pe) == ["file"]
    error_message = "Retain Kerberos, auto-attached CMK identity and the File PE only."
  }
}
run "hsm_backup_contract" {
  command = plan
  variables {
    subscription_acronym              = "idt"
    workload                          = "hsmbackup"
    account_replication_type          = "GZRS"
    infrastructure_encryption_enabled = true
    shared_access_key_enabled         = true
    default_to_oauth_authentication   = true
    public_network_access_enabled     = false
    network_rules                     = { default_action = "Deny", bypass = ["AzureServices"] }
    blob_delete_retention_days        = 30
    container_delete_retention_days   = 30
    blob_versioning_enabled           = true
    containers                        = { hsm-backup = { name = "hsm-backup", access_type = "private" } }
    private_endpoints                 = { blob = {} }
  }
  assert {
    condition     = module.storage.resource.account_replication_type == "GZRS" && module.storage.resource.infrastructure_encryption_enabled && contains(module.storage.resource.network_rules[0].bypass, "AzureServices") && keys(module.pe) == ["blob"]
    error_message = "HSM backup replication, encryption, trusted access and PE defaults must not change."
  }
  assert {
    condition     = module.pe["blob"].resources["this"].name == "pep-idt-prod-gwc-st-hsmbackup-blob" && module.pe["blob"].resources["this"].resource_group_name == "rg-test-storage" && output.queue_logging.retention_policy_days == 10
    error_message = "Legacy naming, same-RG placement and default Queue logging must stay intact."
  }
}
