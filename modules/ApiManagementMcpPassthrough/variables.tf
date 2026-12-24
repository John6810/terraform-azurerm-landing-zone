variable "api_management_id" {
  description = "ARM ID of the existing API Management service. This module owns only one child publication."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/]+/providers/Microsoft\\.ApiManagement/service/[^/]+$", var.api_management_id))
    error_message = "api_management_id must be an API Management service ARM ID without a trailing slash."
  }
}

variable "name" {
  description = "Stable, unique API and dedicated backend child name within the existing service (letters, digits, hyphens and underscores). Changing it replaces this publication and its backend child only."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$", var.name))
    error_message = "name must contain 1-80 letters, digits, hyphens or underscores, starting with a letter or digit."
  }
}

variable "path_prefix" {
  description = "Unique client path prefix, for example finops. Leading/trailing slashes are normalized; do not include the final /mcp endpoint."
  type        = string
  nullable    = false

  validation {
    condition = try(
      length(trim(var.path_prefix, "/")) <= 340 &&
      can(regex("^[A-Za-z0-9_~.-]+(/[A-Za-z0-9_~.-]+)*$", trim(var.path_prefix, "/"))) &&
      alltrue([for segment in split("/", trim(var.path_prefix, "/")) : !contains([".", ".."], segment)]) &&
      !endswith(lower("/${trim(var.path_prefix, "/")}"), "/mcp"), false
    )
    error_message = "path_prefix must be a nonempty URL path (maximum 340 characters), without query, fragment, dot segments or a final mcp segment."
  }
}

variable "backend_origin" {
  description = "HTTPS origin of the existing MCP backend, e.g. https://mcp.example.com; optional port and trailing slash, no path, query, fragment or credentials."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?/?$", var.backend_origin))
    error_message = "backend_origin must be an HTTPS origin with a DNS hostname, optionally a port, and no backend path or credentials."
  }
}

variable "backend_mcp_path" {
  description = "Exact absolute backend Streamable HTTP endpoint path, e.g. /mcp or /api/mcp. It is used as supplied, including any trailing slash; no suffix is appended."
  type        = string
  default     = "/mcp"
  nullable    = false

  validation {
    condition = (
      can(regex("^/([A-Za-z0-9_~.-]+/)*[A-Za-z0-9_~.-]+/?$", var.backend_mcp_path)) &&
      alltrue([for segment in split("/", var.backend_mcp_path) : !contains([".", ".."], segment)]) &&
      !endswith(lower(trimsuffix(var.backend_mcp_path, "/")), "/mcp/mcp")
    )
    error_message = "backend_mcp_path must be an absolute URL path without query, fragment, dot segments or duplicate /mcp/mcp suffix."
  }
}

variable "access_policy" {
  description = "Entra access contract. Defaults to application_roles with a v2 token; delegated_user requires every configured scp permission. token_version selects issuer, metadata and client claim together (1.0/appid or 2.0/azp). Client application IDs are not object IDs. No tokens or secrets belong in these inputs."
  type = object({
    tenant_id          = string
    audiences          = set(string)
    allowed_client_ids = set(string)
    mode               = optional(string, "application_roles")
    token_version      = optional(string, "2.0")
    required_roles     = optional(set(string), [])
    required_scopes    = optional(set(string), [])
  })
  nullable = false

  validation {
    condition = try(
      can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.access_policy.tenant_id)) &&
      length(var.access_policy.allowed_client_ids) > 0 &&
      alltrue([for id in var.access_policy.allowed_client_ids : can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id))]) &&
      length(var.access_policy.audiences) > 0 &&
      alltrue([for audience in var.access_policy.audiences : length(trimspace(audience)) > 0 && audience == trimspace(audience)]), false
    )
    error_message = "access_policy requires a tenant GUID, a nonempty set of client application GUIDs, and nonempty, non-null audience strings without surrounding whitespace."
  }

  validation {
    condition     = contains(["application_roles", "delegated_user"], var.access_policy.mode) && contains(["1.0", "2.0"], var.access_policy.token_version)
    error_message = "access_policy.mode must be application_roles or delegated_user; token_version must be 1.0 or 2.0."
  }

  validation {
    condition = try(
      var.access_policy.mode == "delegated_user" ? (
        length(var.access_policy.required_roles) == 0 &&
        length(var.access_policy.required_scopes) > 0 &&
        alltrue([for scope in var.access_policy.required_scopes :
          can(regex("^[^\\s]+$", scope)) &&
          !strcontains(scope, "@(") && !strcontains(scope, "@{") &&
          !strcontains(scope, "{{") && !strcontains(scope, "}}")
        ])
        ) : (
        length(var.access_policy.required_scopes) == 0 &&
        length(var.access_policy.required_roles) > 0 &&
        alltrue([for role in var.access_policy.required_roles : length(trimspace(role)) > 0 && role == trimspace(role)])
      ), false
    )
    error_message = "application_roles requires nonempty role strings and no scopes; delegated_user requires nonempty literal scope strings without whitespace, APIM expressions or named-value markers, and no roles. Null collection elements are invalid."
  }
}

variable "backend_api_version" {
  description = "Optional fixed backend api-version query value. The inbound policy overrides all client values with this single value; null leaves the historical policy unchanged. Not a token or secret."
  type        = string
  default     = null

  validation {
    condition     = var.backend_api_version == null ? true : can(regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$", var.backend_api_version))
    error_message = "backend_api_version must be null or 1-128 letters, digits, dots, underscores or hyphens, starting with a letter or digit (for example v1)."
  }
}

variable "backend_origin_header" {
  description = "Optional exact HTTP Origin header required by the backend. This does not change its Host header, TLS name, endpoint or Bearer."
  type        = string
  default     = null

  validation {
    condition     = var.backend_origin_header == null ? true : can(regex("^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$", var.backend_origin_header))
    error_message = "backend_origin_header must be null or an HTTPS origin without a path or trailing slash."
  }
}
