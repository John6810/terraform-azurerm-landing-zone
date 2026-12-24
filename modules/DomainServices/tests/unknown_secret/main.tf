resource "terraform_data" "vault_reference" {
  input = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-vault/providers/Microsoft.KeyVault/vaults/kv-fixture-ldaps"
}

module "test" {
  #checkov:skip=CKV_TF_1: Mock-only fixture of the existing module; the Naming registry dependency and its version are unchanged.
  source = "../.."

  name                = "aadds-fixture"
  location            = "germanywestcentral"
  resource_group_name = "rg-fixture-domain"
  domain_name         = "aadds.example.test"
  replica_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-fixture-domain/providers/Microsoft.Network/virtualNetworks/vnet-fixture/subnets/domain"
  secure_ldap_key_vault = {
    key_vault_id   = terraform_data.vault_reference.output
    secret_name    = "ldaps-fixture"
    secret_version = "11111111111111111111111111111111"
  }
}
