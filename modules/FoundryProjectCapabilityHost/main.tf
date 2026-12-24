resource "azapi_resource" "this" {
  type      = "Microsoft.CognitiveServices/accounts/projects/capabilityHosts@2026-09-01"
  parent_id = var.project_id
  name      = var.name
  body = {
    properties = {
      capabilityHostKind = "Agents"
    }
  }

  # Basic: omit customer-owned data connections and account networking entirely.
  # The exact 2026-09-01 embedded/published schema omits capabilityHostKind.
  # Microsoft's Basic sample sends it on an older API with the same exception.
  # Keep the requested body exact; offline tests do not prove this version's PUT.
  schema_validation_enabled = false
  response_export_values    = []

  lifecycle {
    # The service does not support configuration updates. Renames/replacement
    # need explicit consumer migration approval, never automatic recreation.
    prevent_destroy = true
  }
}
