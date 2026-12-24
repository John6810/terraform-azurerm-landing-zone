terraform {
  required_version = ">= 1.12.0"
  required_providers { azapi = { source = "Azure/azapi", version = "~> 2.14" } }
}
variable "first_tools" {
  type    = map(object({ operation_id = string, description = string }))
  default = { get_module = { operation_id = "get-module", description = "Read one catalogue module." } }
}
module "publication" {
  for_each          = toset(["first", "second"])
  source            = "../../.."
  api_management_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name              = each.key
  path_prefix       = each.key
  backend_url       = "https://portal.example.com"
  openapi_document  = file("${path.module}/../../../examples/pilot/openapi.json")
  tools             = each.key == "first" ? var.first_tools : { get_module = { operation_id = "get-module", description = "Read one catalogue module." } }
  access_policy = {
    tenant_id       = "00000000-0000-0000-0000-000000000002"
    audiences       = ["api://example-portal"]
    required_scopes = ["access_as_user"]
    allowed_roles   = ["Catalogue.Reader"]
  }
}
output "urls" { value = { for key, publication in module.publication : key => publication.mcp_url } }
