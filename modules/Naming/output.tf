###############################################################
# MODULE: Naming - Outputs
# Description: Exposes the Azure/naming 0.4.3 output contract. Callers
#              pick the type they need:
#
#                module.naming.result.key_vault.name
#                module.naming.result.storage_account.name_unique
#                module.naming.result.container_registry.name
#
###############################################################

locals {
  # AVM legacy mode separates APIM segments with hyphens. Changing an
  # existing service name forces replacement, so retain the 0.4.3 formula.
  apim_base  = lower("${join("", var.prefix)}apim${join("", local.suffix)}")
  apim_token = lower(substr(module.this["unique-seed"], 0, var.unique_length))
  apim = merge(module.this.api_management, {
    name        = substr(local.apim_base, 0, 50)
    name_unique = substr("${local.apim_base}${local.apim_token}", 0, 50)
    dashes      = false
    regex       = "^[a-z][a-zA-Z0-9]+$"
  })
  apim_validation = {
    valid_name        = length(regexall(local.apim.regex, local.apim.name)) > 0 && length(local.apim.name) > local.apim.min_length
    valid_name_unique = length(regexall(local.apim.regex, local.apim.name_unique)) > 0
  }
}

output "result" {
  description = "The legacy naming catalogue. Access resource names as result.<type>.name or result.<type>.name_unique."
  value = merge(
    { for key, entry in module.this : key => entry if !contains(["names", "names_by_azure_type"], key) },
    { api_management = local.apim, validation = merge(module.this.validation, { api_management = local.apim_validation }) },
  )
}

###############################################################
# Convenience outputs — the composed suffix and seed, useful for
# debugging or for modules that need the raw segments alongside
# the generated name.
###############################################################
output "suffix" {
  description = "The composed suffix list passed to the upstream module: [subscription_acronym, environment, region_code, workload, ...extra_suffix]."
  value       = tolist(local.suffix)
}

output "unique_seed" {
  description = "The effective unique_seed used by the upstream module (input override, or the joined suffix when null)."
  value       = local.effective_unique_seed
}
