terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azapi = { source = "Azure/azapi", version = "~> 2.10" }
  }
}

resource "terraform_data" "endpoint" {
  input = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.DataFactory/factories/adf/managedVirtualNetworks/default/managedPrivateEndpoints/mpe"
}

module "subject" {
  source = "../.."
  connections = {
    request = {
      selector                        = "adf"
      target_type                     = "kusto"
      target_resource_id              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Kusto/clusters/adx"
      adf_managed_private_endpoint_id = terraform_data.endpoint.output
    }
  }
}

output "keys" {
  description = "Request keys must remain known even while Azure endpoint IDs are computed."
  value       = keys(module.subject.connection_ids)
}
