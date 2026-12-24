# Contoso example. Replace the fictional Git URL with your own module repository.
# MODULES_REF must be the full published commit, never a floating branch.
terraform {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/ApiManagementMcpPassthrough?ref=${get_env("MODULES_REF", "main")}"
}

dependency "apim" {
  config_path = "../../foundations/APIM"
}

inputs = {
  api_management_id   = dependency.apim.outputs.id
  name                = "toolbox"
  path_prefix         = "toolbox"
  backend_origin      = get_env("FOUNDRY_TOOLBOX_BACKEND_ORIGIN") # HTTPS origin only
  backend_mcp_path    = "/api/projects/example/toolboxes/example/versions/1/mcp"
  backend_api_version = "v1" # independent of the Toolbox version in the path

  access_policy = {
    mode          = "delegated_user"
    token_version = "1.0" # attest the actual Foundry token profile before use
    tenant_id     = get_env("ENTRA_TENANT_ID")
    audiences     = ["https://ai.azure.com"]
    # REQUIRED evidence from the Foundry caller: appid for v1, azp for v2.
    # Not the Azure CLI client, user oid, or downstream Dataverse OAuth client.
    allowed_client_ids = [get_env("FOUNDRY_ATTESTED_CLIENT_ID")]
    required_scopes    = ["user_impersonation"]
  }

  # Set only if the backend requires this header; Host/Bearer remain unchanged.
  # backend_origin_header = "https://agent.example.com"
}

# Use output mcp_url directly for a candidate Foundry UserEntraToken connection.
# No APIM subscription key, token, client secret or Dataverse consent in inputs.
