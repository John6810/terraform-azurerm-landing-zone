variable "project_id" {
  description = "ARM ID of an existing Microsoft Foundry project (Microsoft.CognitiveServices/accounts/projects). The account, project and account-level subnet remain caller-owned."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\\s?#]+/providers/Microsoft\\.CognitiveServices/accounts/[^/\\s?#]+/projects/[^/\\s?#]+$", var.project_id))
    error_message = "project_id must be a Foundry project ARM ID, including subscription, resource group, account and project, without whitespace, query, fragment or trailing slash."
  }
}

variable "name" {
  description = "Explicit capability host child name: 4-200 letters, digits, underscores or hyphens, starting with a letter or digit. Check the project's singleton host collection before creation or explicit import."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9_-]{3,199}$", var.name))
    error_message = "name must contain 4-200 letters, digits, underscores or hyphens, starting with a letter or digit."
  }
}
