variable "api_management_id" {
  description = "ARM ID of the existing shared API Management service. Only publication children are managed."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("(?i)^/subscriptions/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/resourceGroups/[^/\\s?#]+/providers/Microsoft\\.ApiManagement/service/[^/\\s?#]+$", var.api_management_id))
    error_message = "api_management_id must be an API Management service ARM ID without a trailing slash."
  }
}

variable "name" {
  description = "Stable MCP API name (1-75 alphanumeric/underscore/hyphen characters, starting with alphanumeric). The dedicated REST API and backend are named <name>-rest; reserve all these names."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9_-]{0,74}$", var.name))
    error_message = "name must contain 1-75 letters, digits, underscores or hyphens, starting with a letter or digit."
  }
}

variable "path_prefix" {
  description = "Client prefix without the final /mcp (for example modules). REST support uses <prefix>-rest. Leading/trailing slashes are normalized; both paths must be reserved on the service."
  type        = string
  nullable    = false
  validation {
    condition = (
      length(trim(var.path_prefix, "/")) <= 120 &&
      can(regex("^[A-Za-z0-9_~.-]+(/[A-Za-z0-9_~.-]+)*$", trim(var.path_prefix, "/"))) &&
      alltrue([for part in split("/", trim(var.path_prefix, "/")) : !contains([".", ".."], part)]) &&
      !endswith(lower("/${trim(var.path_prefix, "/")}"), "/mcp")
    )
    error_message = "path_prefix must be a nonempty URL path of at most 120 characters, without query, fragment, dot segments or a final mcp segment."
  }
}

variable "backend_url" {
  description = "HTTPS REST backend base URL, optionally with a base path; no query, fragment or credentials. API operation paths are appended once. The explicit backend overrides OpenAPI servers."
  type        = string
  nullable    = false
  validation {
    condition = try(
      length(var.backend_url) <= 2000 &&
      can(regex("^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?(/[A-Za-z0-9_~.-]+)*/?$", var.backend_url)) &&
      alltrue([for part in slice(split("/", var.backend_url), 3, length(split("/", var.backend_url))) : !contains([".", ".."], part)]), false
    )
    error_message = "backend_url must be a literal HTTPS URL without credentials, query, fragment or dot segments (maximum 2000 characters)."
  }
}

variable "openapi_document" {
  description = "Inline OpenAPI JSON, 3.0.0-3.0.3 or 3.1.0 (import compatibility only for 3.1). Every operation must have a unique canonical lower-kebab operationId, at most 76 characters. No credentials or external references."
  type        = string
  nullable    = false
  validation {
    condition = try(
      can(regex("^3\\.(0\\.[0-3]|1\\.0)$", jsondecode(var.openapi_document).openapi)) &&
      length(trimspace(jsondecode(var.openapi_document).info.title)) > 0 &&
      length(keys(jsondecode(var.openapi_document).paths)) > 0 &&
      length(base64encode(var.openapi_document)) / 4 * 3 - (endswith(base64encode(var.openapi_document), "==") ? 2 : endswith(base64encode(var.openapi_document), "=") ? 1 : 0) <= 4194304,
      false
    )
    error_message = "openapi_document must be a JSON OpenAPI 3.0.0-3.0.3 or 3.1.0 document with info.title and nonempty paths, at most 4 MiB."
  }
  validation {
    condition = try(
      length(flatten([for item in jsondecode(var.openapi_document).paths : [for method, operation in item : operation.operationId if contains(["get", "put", "post", "delete", "options", "head", "patch"], method)]])) > 0 &&
      alltrue(flatten([for item in jsondecode(var.openapi_document).paths : [for method, operation in item : can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", operation.operationId)) && length(operation.operationId) <= 76 if contains(["get", "put", "post", "delete", "options", "head", "patch"], method)]])) &&
      length(distinct(flatten([for item in jsondecode(var.openapi_document).paths : [for method, operation in item : operation.operationId if contains(["get", "put", "post", "delete", "options", "head", "patch"], method)]]))) == length(flatten([for item in jsondecode(var.openapi_document).paths : [for method, operation in item : operation.operationId if contains(["get", "put", "post", "delete", "options", "head", "patch"], method)]])) &&
      alltrue([for path, item in jsondecode(var.openapi_document).paths : startswith(path, "/") && !strcontains(path, "?") && !can(item.trace)]) &&
      alltrue([for ref in regexall("\"\\$ref\"\\s*:\\s*\"([^\"]*)\"", var.openapi_document) : startswith(ref[0], "#/")]), false
    )
    error_message = "All operations need distinct canonical lower-kebab operationIds of 1-76 characters. Paths must start with / without query/TRACE; $ref must be internal."
  }
  validation {
    condition = try(alltrue(flatten([for item in jsondecode(var.openapi_document).paths : [for method, operation in item : [for parameter in concat(try(item.parameters, []), try(operation.parameters, [])) :
      !can(parameter["$ref"]) && !contains(local.credential_names, lower(parameter.name))
    ] if contains(["get", "put", "post", "delete", "options", "head", "patch"], method)]])), false)
    error_message = "Operation/path parameters must be inline and must not expose Authorization, cookies, subscription keys or token parameters to MCP tools. Model authentication with the module policy, not tool arguments."
  }
}

variable "tools" {
  description = "Explicit MCP allowlist keyed by stable MCP tool name. Each entry selects one canonical OpenAPI operation_id and a nonempty description (at most 1000 characters). Empty map deliberately publishes no tools."
  type = map(object({
    operation_id = string
    description  = string
  }))
  nullable = false
  validation {
    condition = try(
      length(distinct([for name in keys(var.tools) : lower(name)])) == length(var.tools) &&
      alltrue([for name, tool in var.tools :
        can(regex("^[A-Za-z0-9_](?:[A-Za-z0-9_-]{0,62}[A-Za-z0-9_])?$", name)) &&
        contains([for op in local.operations : op.id], tool.operation_id) &&
        length(trimspace(tool.description)) > 0 && length(tool.description) <= 1000
      ]), false
    )
    error_message = "Tool keys must be distinct ignoring case, 1-64 letters/digits/_/- without edge hyphens. Each entry needs an existing operation_id and a description of 1-1000 characters."
  }
}

variable "access_policy" {
  description = "Delegated authorization on BOTH APIs: exact tenant/profile/audience, ALL required scopes and ANY allowed role. Optional client allowlist checks appid (v1) or azp (v2). Literal nonsecret values only."
  type = object({
    tenant_id          = string
    audiences          = set(string)
    required_scopes    = set(string)
    allowed_roles      = set(string)
    token_version      = optional(string, "2.0")
    allowed_client_ids = optional(set(string), [])
  })
  nullable = false
  validation {
    condition = try(
      can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.access_policy.tenant_id)) &&
      contains(["1.0", "2.0"], var.access_policy.token_version) &&
      alltrue([for id in var.access_policy.allowed_client_ids : can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id))]) &&
      length(var.access_policy.audiences) > 0 && length(var.access_policy.required_scopes) > 0 && length(var.access_policy.allowed_roles) > 0 &&
      alltrue([for value in concat(tolist(var.access_policy.audiences), tolist(var.access_policy.required_scopes), tolist(var.access_policy.allowed_roles)) :
        length(trimspace(value)) > 0 && value == trimspace(value) && !strcontains(value, "@(") && !strcontains(value, "@{") && !strcontains(value, "{{") && !strcontains(value, "}}")
      ]) && alltrue([for scope in var.access_policy.required_scopes : can(regex("^[^\\s]+$", scope))]), false
    )
    error_message = "access_policy requires a tenant GUID, profile 1.0/2.0, nonempty literal audiences/scopes/roles and valid optional client GUIDs. Scopes must be individual values without whitespace; expressions/named values are forbidden."
  }
}

variable "backend_origin_header" {
  description = "Optional HTTPS Origin header for the REST backend; does not replace its Host or the user's Bearer."
  type        = string
  default     = null
  validation {
    condition     = var.backend_origin_header == null ? true : can(regex("^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$", var.backend_origin_header))
    error_message = "backend_origin_header must be null or an HTTPS origin without path or trailing slash."
  }
}

variable "require_private_gateway" {
  description = "Require ARM to confirm publicNetworkAccess=Disabled and an Approved private endpoint before creating publication children. Does not prove client DNS or data-plane reachability."
  type        = bool
  default     = true
  nullable    = false
}
