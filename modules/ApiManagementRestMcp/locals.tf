locals {
  api_type    = "Microsoft.ApiManagement/service/apis@2025-09-01-preview"
  prefix      = trim(var.path_prefix, "/")
  backend_url = trimsuffix(var.backend_url, "/")
  api_names   = { rest = "${var.name}-rest", mcp = var.name }
  api_paths   = { rest = "${local.prefix}-rest", mcp = local.prefix }
  document    = try(jsondecode(var.openapi_document), {})
  operations = try(flatten([for path, item in local.document.paths : [for method, operation in item : {
    id           = try(operation.operationId, null)
    method       = upper(method)
    url_template = path
    parameters   = concat(try(item.parameters, []), try(operation.parameters, []))
  } if contains(["get", "put", "post", "delete", "options", "head", "patch"], method)]]), [])
  credential_names  = ["authorization", "proxy-authorization", "ocp-apim-subscription-key", "cookie", "set-cookie", "access_token", "id_token", "refresh_token", "token", "subscription-key"]
  imported_document = merge(local.document, { servers = [{ url = local.backend_url }] })
  tenant_id         = lower(var.access_policy.tenant_id)
  token_v1          = var.access_policy.token_version == "1.0"
  issuer            = local.token_v1 ? "https://sts.windows.net/${local.tenant_id}/" : "https://login.microsoftonline.com/${local.tenant_id}/v2.0"
  openid_config     = "https://login.microsoftonline.com/${local.tenant_id}${local.token_v1 ? "" : "/v2.0"}/.well-known/openid-configuration"
  audiences         = [for value in sort(var.access_policy.audiences) : replace(replace(replace(value, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")]
  scopes            = [for value in sort(var.access_policy.required_scopes) : replace(replace(replace(value, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")]
  roles             = [for value in sort(var.access_policy.allowed_roles) : replace(replace(replace(value, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")]
  desired_policy = { for leg in keys(local.api_names) : leg => templatefile("${path.module}/policy.xml.tftpl", {
    tenant_id             = local.tenant_id
    audiences             = local.audiences
    scopes                = local.scopes
    roles                 = local.roles
    client_ids            = sort([for id in var.access_policy.allowed_client_ids : lower(id)])
    client_claim          = local.token_v1 ? "appid" : "azp"
    token_version         = var.access_policy.token_version
    issuer                = local.issuer
    openid_config         = local.openid_config
    rest                  = leg == "rest"
    backend_name          = "${var.name}-rest"
    backend_origin_header = var.backend_origin_header
  }) }
  # ARM reformats rawxml. Reuse only whitespace/comment-equivalent readback;
  # claim values, expressions and actual policy changes remain managed.
  observed_policy = { for leg in keys(local.api_names) : leg => try(data.azapi_resource.current_policy[leg].output.properties.value, null) }
  policy = { for leg, desired in local.desired_policy : leg => try(
    replace(trimspace(replace(local.observed_policy[leg], "/(?s)<!--.*?-->/", "")), "/>\\s+</", "><") ==
    replace(trimspace(replace(desired, "/(?s)<!--.*?-->/", "")), "/>\\s+</", "><") ? local.observed_policy[leg] : desired,
    desired
  ) }
  diagnostic_message = {
    body    = { bytes = 0 }
    headers = []
    dataMasking = {
      headers     = [for name in ["Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key", "Cookie", "Set-Cookie"] : { mode = "Mask", value = name }]
      queryParams = [for name in ["access_token", "id_token", "refresh_token", "token", "code", "subscription-key"] : { mode = "Hide", value = name }]
    }
  }
}
