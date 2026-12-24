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

locals { inputs = jsondecode(file("${path.module}/../platform.json")).components.access }
module "subject" {
  source               = "../../../../RbacAssignments"
  identity_assignments = local.inputs.identity_assignments
}
