variable "dashboards" {
  description = "Stable logical key => dashboard JSON string. Each dashboard must supply its existing UID and title. Server id/version fields are cleared."
  type        = map(string)
  default     = {}
  nullable    = false
  validation {
    condition = alltrue([for content in values(var.dashboards) :
      can(keys(jsondecode(content))) && try(length(jsondecode(content).uid) > 0, false) && try(length(jsondecode(content).title) > 0, false)
    ])
    error_message = "Each dashboard must be a JSON object with a nonempty uid and title."
  }
  validation {
    condition     = length(distinct([for content in values(var.dashboards) : try(jsondecode(content).uid, "")])) == length(var.dashboards)
    error_message = "Dashboard UIDs must be unique within the module."
  }
}

variable "org_id" {
  description = "Grafana organization ID; also configure the caller's provider consistently."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^[1-9][0-9]*$", var.org_id))
    error_message = "org_id must be a positive integer encoded as a string."
  }
}

variable "folder_uid" {
  description = "UID of the existing folder, or the explicit UID to create/manage."
  type        = string
  nullable    = false
  validation {
    condition     = length(var.folder_uid) > 0
    error_message = "folder_uid must not be empty."
  }
}

variable "dashboard_folder_uids" {
  description = "Optional folder UID overrides, keyed by the stable dashboards map key. Unspecified dashboards retain the default folder."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for key in keys(var.dashboard_folder_uids) : contains(keys(var.dashboards), key)])
    error_message = "Each dashboard_folder_uids key must match an entry in dashboards."
  }

  validation {
    condition     = alltrue([for uid in values(var.dashboard_folder_uids) : try(length(trimspace(uid)) > 0, false)])
    error_message = "Each dashboard_folder_uids value must be a non-null, nonempty folder UID and must not contain only whitespace."
  }
}

variable "manage_folder" {
  description = "False uses an existing folder without owning it. True manages the folder; import it first if it already exists."
  type        = bool
  default     = false
  nullable    = false
}

variable "folder_title" {
  description = "Required title when manage_folder is true; unused for an externally managed folder."
  type        = string
  default     = null
  validation {
    condition     = !var.manage_folder || try(length(trimspace(var.folder_title)) > 0, false)
    error_message = "folder_title is required when manage_folder is true."
  }
}
