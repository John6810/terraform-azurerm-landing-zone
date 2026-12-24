# Contoso example. Replace the fictional Git URL with your own module repository.
# All settings are nonsecret; no token is a Terraform input.
terraform {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/ApiManagementMcpPassthrough?ref=${get_env("MODULES_REF", "main")}" # full published SHA
}

dependency "apim" {
  config_path = "../../foundations/APIM" # existing consumer unit exporting id
}

inputs = {
  api_management_id = dependency.apim.outputs.id
  name              = "finops"
  path_prefix       = "finops"
  backend_origin    = get_env("FINOPS_MCP_BACKEND_ORIGIN") # e.g. https://finops.example.com
  # APIM backend URL is this origin; the API endpoint carries /mcp exactly once.
  backend_mcp_path = "/mcp" # use the existing server's exact path

  access_policy = {
    tenant_id          = get_env("ENTRA_TENANT_ID")
    audiences          = [get_env("FINOPS_API_CLIENT_ID")]   # actual Entra v2 aud
    allowed_client_ids = [get_env("FINOPS_AGENT_CLIENT_ID")] # azp; not principal oid
    required_roles     = ["FinOps.Read"]
  }

  # If required by backend origin validation, set this to an accepted origin.
  # backend_origin_header = "https://agent.example.com"
}

# Pass output mcp_url directly to Foundry: https://<gateway>/finops/mcp.
# Foundry must obtain the original Entra v2 Bearer for the backend API audience.
# APIM and the backend validate this same token. No APIM subscription key.
