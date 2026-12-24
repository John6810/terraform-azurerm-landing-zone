# Synthetic example: replace IDs, roles, backend and OpenAPI in the consumer.
# The provider configuration and remote state belong to the consumer root.
terraform {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/ApiManagementRestMcp?ref=${get_env("MODULES_REF", "main")}" # Full published main SHA.
}

inputs = {
  api_management_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name              = "modules"
  path_prefix       = "modules"
  backend_url       = "https://portal.example.com"
  openapi_document  = file("${get_terragrunt_dir()}/openapi.json")

  tools = {
    get_module = { operation_id = "get-module", description = "Read a module's inputs, outputs, dependencies and catalogue revision." }
    # Add only after the backend and delegated destination checks are accepted:
    # search_modules    = { operation_id = "search-modules", description = "Search the module catalogue." }
    # preview_terragrunt = { operation_id = "preview-terragrunt", description = "Preview for a destination the user is authorized to access." }
  }

  access_policy = {
    tenant_id          = "00000000-0000-0000-0000-000000000002"
    audiences          = ["api://example-portal"]
    required_scopes    = ["access_as_user"]
    allowed_roles      = ["Catalogue.Reader", "Catalogue.Contributor"]
    allowed_client_ids = ["00000000-0000-0000-0000-000000000003"] # Attested caller application, not backend identity.
    token_version      = "2.0"
  }
  # backend_origin_header = "https://client.example.com"
}
