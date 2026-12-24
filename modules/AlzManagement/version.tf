terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azurerm = {
      source = "hashicorp/azurerm"
      # The pinned management AVM 0.10.0 requires the AzureRM 4.x line.
      version = "~> 4.35"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.9.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.12"
    }
  }
}
