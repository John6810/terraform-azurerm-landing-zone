# ARM-only extension: neither activation, backup nor local HSM RBAC is involved.
# Read only when opted in, so existing consumers acquire no new API operations.
data "azapi_resource" "backup_identity_target" {
  count = var.manage_backup_identity_attachment && var.enable_backup_identity ? 1 : 0

  type        = "Microsoft.KeyVault/managedHSMs@2024-11-01"
  resource_id = module.hsm.id
  response_export_values = {
    identity_type              = "identity.type"
    user_assigned_identity_ids = "keys(identity.userAssignedIdentities || `{}`)"
  }
}

locals {
  existing_hsm_identity_type = try(data.azapi_resource.backup_identity_target[0].output.identity_type, null)
  # Keep an existing system-assigned identity when adding the backup UAMI.
  backup_attachment_identity_type = try(strcontains(local.existing_hsm_identity_type, "SystemAssigned"), false) ? "SystemAssigned,UserAssigned" : "UserAssigned"

  backup_identity_id        = try(module.backup_identity[0].id, null)
  existing_hsm_identity_ids = var.manage_backup_identity_attachment && var.enable_backup_identity ? data.azapi_resource.backup_identity_target[0].output.user_assigned_identity_ids : []
  backup_identity_id_matches = [
    for existing_id in local.existing_hsm_identity_ids : existing_id
    if lower(existing_id) == try(lower(local.backup_identity_id), null)
  ]
  # ARM IDs compare case-insensitively, but AzAPI merges JSON map keys using
  # their exact spelling. Reuse the GET key to avoid a duplicate UAMI in the PUT.
  # Ambiguous matches are rejected by the precondition before any update.
  backup_attachment_identity_id = length(local.backup_identity_id_matches) == 1 ? local.backup_identity_id_matches[0] : local.backup_identity_id
}

resource "azapi_update_resource" "backup_identity_attachment" {
  count = var.manage_backup_identity_attachment && var.enable_backup_identity ? 1 : 0

  type        = "Microsoft.KeyVault/managedHSMs@2024-11-01"
  resource_id = module.hsm.id
  body = {
    identity = {
      type = local.backup_attachment_identity_type
      # AzAPI recursively merges maps with a fresh ARM GET. Unlisted UAMIs
      # remain in the request; this is additive, not ownership of the full set.
      userAssignedIdentities = { (local.backup_attachment_identity_id) = {} }
    }
  }
  response_export_values = ["identity"]

  lifecycle {
    precondition {
      condition     = length(local.backup_identity_id_matches) <= 1
      error_message = "Multiple existing HSM identity keys match the backup UAMI ignoring case; refusing an ambiguous attachment update."
    }
    precondition {
      condition = local.existing_hsm_identity_type == null ? true : contains([
        "None", "SystemAssigned", "UserAssigned", "SystemAssigned,UserAssigned", "SystemAssigned, UserAssigned",
      ], local.existing_hsm_identity_type)
      error_message = "Unrecognized HSM identity type; refusing to replace its identity configuration."
    }
  }
}
