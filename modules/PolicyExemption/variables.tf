###############################################################
# MODULE: PolicyExemption - Variables
# Creates Azure Policy exemptions scoped to Resource Groups,
# Subscriptions, or Management Groups.
# Each exemption carries its own scope, so one deployment can
# cover multiple scopes in one apply.
###############################################################

variable "exemptions" {
  type = map(object({
    # ─── Scope — exactly ONE of the following must be set ────
    resource_group_id   = optional(string)
    subscription_id     = optional(string)
    management_group_id = optional(string)
    resource_id         = optional(string)

    # ─── Exemption details ──────────────────────────────────
    policy_assignment_id            = string
    exemption_category              = optional(string, "Waiver")
    display_name                    = string
    description                     = optional(string)
    expires_on                      = optional(string)
    policy_definition_reference_ids = optional(list(string))
    metadata                        = optional(map(string))
  }))
  description = <<-EOT
  Map of policy exemptions. Key = exemption name (must be unique within scope).

  Exactly ONE of these must be set per exemption:
    - resource_group_id   : full RG resource ID
    - subscription_id     : full subscription path (/subscriptions/<guid>)
    - management_group_id : full MG resource ID
    - resource_id         : full ID of an INDIVIDUAL resource. Microsoft-recommended for
                            specific / time-bound cases (vs a broad-scope exclusion), and the
                            exemption is auto-removed when its parent resource is deleted —
                            so a name-hashed AKS VMSS recreated with the node pool leaves no
                            phantom exemption behind.

  Other fields:
    - policy_assignment_id            : full resource ID of the policy assignment to exempt.
    - exemption_category              : 'Waiver' (accept risk) or 'Mitigated' (compensating control).
    - display_name                    : human-readable name shown in the portal.
    - description                     : justification — MANDATORY for audit trail.
    - expires_on                      : RFC3339 timestamp. Without it, exemption is permanent.
    - policy_definition_reference_ids : for initiative-scoped assignments, list of specific child
                                         policies to exempt. Empty = exempt all child policies.
    - metadata                        : free-form tags (owner, ticket ID, etc.).
  EOT
  nullable    = false

  validation {
    condition = alltrue([
      for e in var.exemptions :
      length(compact([
        try(e.resource_group_id, null),
        try(e.subscription_id, null),
        try(e.management_group_id, null),
        try(e.resource_id, null),
      ])) == 1
    ])
    error_message = "Each exemption must set exactly ONE of resource_group_id, subscription_id, management_group_id, or resource_id."
  }

  validation {
    condition = alltrue([
      for e in var.exemptions :
      e.resource_group_id == null || can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+$", e.resource_group_id))
    ])
    error_message = "resource_group_id must be a valid Azure Resource Group resource ID."
  }

  validation {
    condition = alltrue([
      for e in var.exemptions :
      e.management_group_id == null || can(regex("^/providers/Microsoft\\.Management/managementGroups/[^/]+$", e.management_group_id))
    ])
    error_message = "management_group_id must be a valid Azure Management Group resource ID."
  }

  validation {
    condition = alltrue([
      for e in var.exemptions :
      e.subscription_id == null || can(regex("^/subscriptions/[0-9a-fA-F-]{36}$", e.subscription_id))
    ])
    error_message = "subscription_id must be a full subscription path: /subscriptions/<sub-guid>."
  }

  validation {
    # NOTE: intentionally NOT the anchored RG regex — a resource ID has segments after the
    # RG (…/providers/<type>/<name>[/<sub-type>/<sub-name>…]), so it must allow anything past
    # /providers/ to accept nested resources (e.g. a VMSS, or a disk under a VMSS).
    condition = alltrue([
      for e in var.exemptions :
      e.resource_id == null || can(regex("^/subscriptions/[0-9a-fA-F-]{36}/resourceGroups/[^/]+/providers/.+$", e.resource_id))
    ])
    error_message = "resource_id must be a full Azure resource ID (/subscriptions/<guid>/resourceGroups/<rg>/providers/<type>/<name>…)."
  }

  validation {
    condition     = alltrue([for k in keys(var.exemptions) : length(k) <= 64])
    error_message = "Exemption names (map keys) must not exceed 64 characters (Azure API limit)."
  }

  validation {
    condition = alltrue([
      for e in var.exemptions :
      e.expires_on == null || can(regex(
        "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?Z$",
        e.expires_on
      ))
    ])
    error_message = "expires_on must be a UTC ISO 8601 datetime string (e.g. \"2027-12-31T23:59:00Z\")."
  }

  validation {
    condition = alltrue([
      for e in var.exemptions : contains(["Waiver", "Mitigated"], e.exemption_category)
    ])
    error_message = "exemption_category must be either 'Waiver' or 'Mitigated'."
  }
}
