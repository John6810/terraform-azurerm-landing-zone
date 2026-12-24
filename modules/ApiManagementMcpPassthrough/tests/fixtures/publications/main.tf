terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.14"
    }
  }
}

variable "publications" {
  description = "Synthetic independently keyed publications on one existing gateway."
  type        = set(string)
  default     = ["finops", "catalog"]
}

module "publication" {
  source   = "../../.."
  for_each = var.publications

  api_management_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name              = each.key
  path_prefix       = each.key
  backend_origin    = "https://${each.key}.example.com"
  access_policy = {
    tenant_id          = "00000000-0000-0000-0000-000000000002"
    audiences          = ["00000000-0000-0000-0000-000000000003"]
    allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
    required_roles     = ["${each.key}.Read"]
  }
}

output "ids" {
  description = "Child API IDs by stable publication key."
  value       = { for name, publication in module.publication : name => publication.id }
}

output "urls" {
  description = "Independent client URLs."
  value       = { for name, publication in module.publication : name => publication.mcp_url }
}
