variable "name_suffix" {
  type        = string
  description = "House suffix, for example svc-prod-gwc-sample."
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,45}$", var.name_suffix))
    error_message = "Use 3-46 lowercase alphanumeric/hyphen characters."
  }
}
variable "location" {
  type        = string
  description = "Same Azure region as the existing Azure Monitor workspace."
}
variable "resource_group_name" {
  type        = string
  description = "Existing monitoring resource group."
}
variable "resource_group_id" {
  type        = string
  description = "Existing monitoring resource group ARM ID."
}
variable "azure_monitor_workspace_id" {
  type        = string
  description = "Existing AMW for metrics. No new AMW or private endpoint is created."
  validation {
    condition     = can(regex("/providers/Microsoft.Monitor/accounts/[^/]+$", var.azure_monitor_workspace_id))
    error_message = "An Azure Monitor workspace resource ID is required."
  }
}
variable "oidc_issuer_url" {
  type        = string
  description = "Issuer of the existing AKS cluster."
}
variable "namespace" {
  type        = string
  description = "Kubernetes namespace for the dedicated collector identity."
}
variable "service_account_name" {
  type        = string
  default     = "defacto-otel"
  description = "Only this ServiceAccount can use the collector identity."
}
variable "daily_quota_gb" {
  type        = number
  default     = 0.1
  description = "Dedicated logs/traces workspace safety cap; not an exact billing limit."
  validation {
    condition     = var.daily_quota_gb > 0 && var.daily_quota_gb <= 1
    error_message = "This bounded onboarding module requires a cap greater than zero and at most 1 GB/day."
  }
}
variable "tags" {
  type        = map(string)
  default     = {}
  description = "Tags inherited from the landing zone."
}
