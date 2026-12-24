terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    azuread = { source = "hashicorp/azuread", version = "~> 3.8" }
    azapi   = { source = "Azure/azapi", version = "~> 2.0" }
    time    = { source = "hashicorp/time", version = ">= 0.9.0" }
    random  = { source = "hashicorp/random", version = ">= 3.0" }
  }
}

locals { inputs = jsondecode(file("${path.module}/../platform.json")).components.des }
module "subject" {
  source                    = "../../../../DiskEncryptionSet"
  location                  = local.inputs.location
  resource_group_name       = local.inputs.resource_group_name
  key_vault_id              = local.inputs.key_vault_id
  key_vault_key_id          = local.inputs.key_vault_key_id
  auto_key_rotation_enabled = local.inputs.auto_key_rotation_enabled
  encryption_type           = local.inputs.encryption_type
  identity_type             = local.inputs.identity_type
  tags                      = local.inputs.tags
  subscription_acronym      = "net"
  environment               = "prod"
  region_code               = "gwc"
  workload                  = "palo-in"
}
