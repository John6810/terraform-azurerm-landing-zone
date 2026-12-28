###############################################################
# Module AlzArchitecture - ALZ Management Groups + Policies
###############################################################
# Wraps Azure/avm-ptn-alz/azurerm
# Creates: Management Group hierarchy, subscription placement,
#          policy assignments (AMBA, DDoS, Defender, Backup)
###############################################################

module "alz_architecture" {
  source             = "Azure/avm-ptn-alz/azurerm"
  version            = "0.24.1"
  enable_telemetry   = var.enable_telemetry
  architecture_name  = var.architecture_name
  parent_resource_id = var.management_root_id
  location           = var.location

  # ── Subscription Placement ──────────────────────────────────
  subscription_placement                                           = var.subscription_placement
  subscription_placement_destroy_behavior                          = var.subscription_placement_destroy_behavior
  subscription_placement_destroy_custom_target_management_group_id = var.subscription_placement_destroy_custom_target_management_group_id

  # ── Hierarchy Settings ─────────────────────────────────────
  management_group_hierarchy_settings = var.management_group_hierarchy_settings

  # ── Provider behaviour (eventual consistency + non-compliance msgs) ──
  retries                                           = var.retries
  policy_assignment_non_compliance_message_settings = var.policy_assignment_non_compliance_message_settings

  # ── Policy Assignments Modifications ────────────────────────
  policy_assignments_to_modify = local.policy_assignments_to_modify
  policy_default_values        = local.policy_default_values
}

locals {
  # The initiative builds shared zone IDs whenever the DNS subscription is set.
  private_dns_zone_scope = var.private_dns_zone_resource_group_name == null || var.private_dns_zone_resource_group_name == "" ? {} : {
    private_dns_zone_subscription_id     = jsonencode({ value = var.connectivity_subscription_id })
    private_dns_zone_resource_group_name = jsonencode({ value = var.private_dns_zone_resource_group_name })
  }

  policy_default_values = merge(local.private_dns_zone_scope, {
    amba_alz_management_subscription_id            = jsonencode({ value = var.management_subscription_id })
    amba_alz_resource_group_location               = jsonencode({ value = var.location })
    amba_alz_resource_group_name                   = jsonencode({ value = var.amba_resource_group_name })
    amba_alz_resource_group_tags                   = jsonencode({ value = var.amba_resource_group_tags })
    amba_alz_byo_user_assigned_managed_identity_id = jsonencode({ value = var.ama_identity_id })
    amba_alz_disable_tag_name                      = jsonencode({ value = var.amba_disable_tag_name })
    amba_alz_disable_tag_values                    = jsonencode({ value = var.amba_disable_tag_values })
    amba_alz_action_group_email                    = jsonencode({ value = var.action_group_email })
    amba_alz_byo_action_group                      = jsonencode({ value = var.action_group_ids })
    log_analytics_workspace_id                     = jsonencode({ value = var.log_analytics_workspace_id })
    # AMA Data Collection Rules — the DINE policies associate VMs/Arc machines
    # with these DCRs. Wire them from the AlzManagement module's outputs
    # (dcr_vm_insights_id / dcr_change_tracking_id / dcr_defender_sql_id).
    ama_vm_insights_data_collection_rule_id     = jsonencode({ value = var.dcr_vm_insights_id })
    ama_change_tracking_data_collection_rule_id = jsonencode({ value = var.dcr_change_tracking_id })
    ama_mdfc_sql_data_collection_rule_id        = jsonencode({ value = var.dcr_defender_sql_id })
    # AMA user-assigned managed identity — same class of bug as the AMBA VMSS
    # workaround above: the ALZ lib default value is UNSET, so Deploy-VM-Monitoring,
    # Deploy-VMSS-Monitoring, Deploy-VM-ChangeTrack, Deploy-VMSS-ChangeTrack and
    # Deploy-MDFC-DefSQL-AMA keep the lib's PLACEHOLDER UAMI
    # (/subscriptions/000.../resourceGroups/placeholder/.../placeholder) → the AMA
    # extension cannot authenticate → no guest telemetry. We wire the REAL UAMI
    # (reuse var.ama_identity_id, already used for AMBA). The *_name default feeds
    # DenyAction-DeleteUAMIAMA's resourceName (basename of the UAMI id).
    #   ama_user_assigned_managed_identity_id   -> userAssignedIdentityResourceId
    #   ama_user_assigned_managed_identity_name -> resourceName (DenyAction)
    # Verified against Azure-Landing-Zones-Library platform/alz ref 2026.04.2.
    ama_user_assigned_managed_identity_id   = jsonencode({ value = var.ama_identity_id })
    ama_user_assigned_managed_identity_name = jsonencode({ value = basename(var.ama_identity_id) })
    # Friendly RG names for the DINE-created RGs (MDFC export + Service Health).
    # These keys MUST be declared in the lib's alz_policy_default_values.json —
    # unlike default_location (undeclared → provider hard-fails, see #10884).
    resource_group_name_mdfc                  = jsonencode({ value = var.mdfc_export_resource_group_name })
    resource_group_name_service_health_alerts = jsonencode({ value = var.service_health_resource_group_name })
    private_dns_zone_region                   = jsonencode({ value = var.location })
  })
}
