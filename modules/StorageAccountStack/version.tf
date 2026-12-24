###############################################################
# TERRAFORM BLOCK
# Description: Specifies required Terraform and provider versions
###############################################################
terraform {
  required_version = ">= 1.12.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.9, < 6.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.10"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.9.0"
    }
  }
}
