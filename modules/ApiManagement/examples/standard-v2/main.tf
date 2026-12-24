terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
  }
}

# Illustrative downstream configuration only; no deployment is run by this repo.
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  description = "Target subscription selected explicitly by the downstream caller."
  type        = string
}

variable "integration_subnet_id" {
  description = "Existing dedicated Standard v2 subnet delegated to Microsoft.Web/serverFarms."
  type        = string
}

variable "resource_group_name" {
  description = "Existing resource group owned by the consumer."
  type        = string
}

module "api_management" {
  source = "../.."

  resource_group_name  = var.resource_group_name
  location             = "germanywestcentral"
  subscription_acronym = "app"
  environment          = "nprd"
  region_code          = "gwc"
  workload             = "portal"
  publisher_name       = "Example Organization"
  publisher_email      = "api-team@example.com"
  sku_name             = "StandardV2_1"
  identity             = { type = "SystemAssigned" }

  virtual_network_type          = "External"
  virtual_network_configuration = { subnet_id = var.integration_subnet_id }
  tags                          = { Environment = "NonProduction" }
}

output "id" {
  description = "API Management ARM ID for further consumer composition."
  value       = module.api_management.id
}

output "gateway_url" {
  description = "Default API Management gateway URL."
  value       = module.api_management.gateway_url
}
