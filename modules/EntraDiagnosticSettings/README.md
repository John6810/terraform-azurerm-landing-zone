# EntraDiagnosticSettings

One tenant-level `azurerm_monitor_aad_diagnostic_setting.this`, with an explicit
name, an explicit set of log categories and existing destinations. No naming
prefix is added. The module creates no workspace, Sentinel onboarding, role,
Graph consent, key or network resource and contains no provider configuration,
discovery, provisioner or automatic import.

## Scope and authentication

The setting belongs to `/providers/Microsoft.aadiam` in the **caller provider's
tenant**, not to the provider's selected subscription. Destination ARM IDs can
refer to subscription resources; this does not change the diagnostic's scope.
Configure authentication in the calling root module and use an already authorized
session for import, refresh and changes. No credentials are module inputs.

- **Human administration:** Microsoft Learn documents an Azure subscription,
  an existing destination and the Entra **Security Administrator** role for
  configuring general tenant diagnostic settings in the Entra admin center.
  Custom security attribute logs instead require **Attribute Log Administrator**.
  These portal prerequisites do not replace the ARM authorization needed by the
  Terraform execution identity.
- **Service principal / Terraform:** the AzureRM **4.80.0** resource documentation
  requires **Contributor at `/providers/Microsoft.aadiam`**. Subscription-scoped
  Contributor is not equivalent to this tenant-provider scope. The provider also
  documents root User Access Administrator privileges for the administrator
  performing that assignment. Role assignment/elevation is an administrative
  prerequisite, not an operation of this module or this change.
- Existing destination permissions, licensing and category availability must be
  verified in the target tenant. This module does not extend Platform's SPN
  permissions, discover categories or validate live ingestion.

References: [Entra diagnostic settings prerequisites and setup](https://learn.microsoft.com/entra/identity/monitoring-health/howto-configure-diagnostic-settings)
and [AzureRM 4.80.0 resource documentation](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.80.0/website/docs/r/monitor_aad_diagnostic_setting.html.markdown).

## Inputs

| Name | Type | Default | Contract |
|------|------|---------|----------|
| `name` | `string` | Required | Explicit, nonblank existing or new diagnostic name. No automatic naming or normalization. |
| `enabled_log_categories` | `set(string)` | Required | Nonempty, no null/empty/whitespace-only entries. Passed verbatim; no static allowlist or implicit streams. |
| `log_analytics_workspace_id` | `string` | `null` | Existing Log Analytics workspace ARM ID. |
| `storage_account_id` | `string` | `null` | Existing Storage account ARM ID. |
| `eventhub_authorization_rule_id` | `string` | `null` | Existing **namespace-level** Event Hub authorization rule ARM ID, not an event-hub-scoped rule. |
| `eventhub_name` | `string` | `null` | Requires an authorization rule. Without a name, the rule retains Azure's default Event Hub behavior. |

At least one valid destination ID is required. LAW, Storage and Event Hub may be
configured simultaneously on the **same setting**. Validation checks ID shape,
not existence or permissions. The optional inputs are nullable; blank IDs are
invalid. There is no `allLogs` default. Preserve Azure category casing:
`SignInLogs` is a category; `SigninLogs` is a Log Analytics table name.

## Adoption example: preserve an existing export

This synthetic example configures a tenant diagnostic setting with one Log
Analytics destination. Its ten categories are example inputs, not module
defaults or a real tenant inventory. `RiskyAgents` and `AgentRiskEvents` are
accepted without a static allowlist. Choose the categories and destinations
required by the consumer; the module does not add unconfigured categories.

```hcl
module "entra_diagnostics" {
  # For a remote consumer, use the Modules git source pinned to the published SHA.
  source = "../EntraDiagnosticSettings"

  name = "setByPolicy-LogAnalytics"
  enabled_log_categories = [
    "AuditLogs",
    "SignInLogs",
    "ServicePrincipalSignInLogs",
    "ManagedIdentitySignInLogs",
    "RiskyUsers",
    "UserRiskEvents",
    "RiskyServicePrincipals",
    "ServicePrincipalRiskEvents",
    "RiskyAgents",
    "AgentRiskEvents",
  ]
  # Resolve the existing destination workspace ID in the consumer.
  log_analytics_workspace_id = var.existing_management_workspace_id
}

import {
  to = module.entra_diagnostics.azurerm_monitor_aad_diagnostic_setting.this
  id = "/providers/Microsoft.AADIAM/diagnosticSettings/setByPolicy-LogAnalytics"
}
```

Define `existing_management_workspace_id` using the consumer's intended workspace
ARM ID. Use the existing diagnostic name and its complete import ID, including
the leading `/providers/` path, rather than copying the example name unchanged.
The resource address is stable and unindexed; retain the consumer module label.
The import block above belongs in the consumer, not inside this leaf module.

Before adoption, compare the complete live inventory with the configuration,
including every destination and category. A multi-destination setting must
explicitly supply **all** existing destinations; a null input does not mean
"discover and preserve the remote value". Retention policies are not exposed
by this module; AzureRM 4.80.0 deprecates that block. If a legacy setting has such
metadata, review the actual import plan rather than assuming a no-op.

The consumer must review an authorized import plan that preserves the current
export before proposing a separate destination change.
These mocked tests do not prove a no-op adoption, tenant authorization or
uninterrupted collection. Verify ingestion as part of the consumer's migration;
do not delete and recreate the current export as an adoption shortcut. No import,
plan against a tenant, apply or state operation is executed from this repository.

### Multiple destinations

For a setting already using all three destination types, pass all four fields:

```hcl
log_analytics_workspace_id     = var.existing_workspace_id
storage_account_id             = var.existing_storage_account_id
eventhub_authorization_rule_id = var.existing_namespace_authorization_rule_id
eventhub_name                  = var.existing_eventhub_name
```

## Changes and provider replacements

Verified against the [AzureRM 4.80.0 implementation](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.80.0/internal/services/monitor/monitor_aad_diagnostic_setting_resource.go)
and its installed provider schema (AAD diagnostic API `2017-04-01`):

| Changed field | AzureRM 4.80.0 behavior |
|---------------|-------------------------|
| `name` | Forces replacement. Preserve the imported name. |
| `storage_account_id` | Forces replacement, including adding or removing the destination. |
| `eventhub_authorization_rule_id` | Forces replacement, including adding or removing the destination. |
| `eventhub_name` | Forces replacement, including changing between null and a name. |
| `log_analytics_workspace_id` | Supports an in-place update; still requires a reviewed consumer plan. |
| `enabled_log_categories` | Supports in-place updates; the explicit set controls the selected logs. |

The module has no `ignore_changes` and does not suppress these differences.
Changing destinations is a collection change even when Terraform shows an
in-place update. This module cannot guarantee continuity solely from a mock plan.

## Outputs

| Name | Description |
|------|-------------|
| `id` | Diagnostic setting ARM ID at tenant scope. |
| `name` | Explicit diagnostic setting name. |
| `enabled_log_categories` | Configured set of categories, with original case. |
| `destinations` | Object with all four destination inputs; omitted inputs remain null. |

## Compatibility and tests

This revision requires Terraform `>= 1.12.0` and AzureRM `~> 5.0`.
The 4.80.0 observations above describe the previous provider's behavior.
`tests/basic.tftest.hcl` uses only mocked-provider `command = plan` runs: LAW
inventory, simultaneous destinations, Storage-only, Event Hub without a name,
future categories, outputs, invalid categories/destinations and input guards.
The existing SecuritySentinel suite remains unchanged.

The offline runner copies modules outside the checkout and runs fmt, init with
`-backend=false`, validate, mocked tests and graph checks. Its Entra graph check
requires exactly this one diagnostic resource, with no auxiliary resource or
data-source nodes. To reproduce the exact provider version, supply a reviewed
lockfile from a temporary configuration requiring `azurerm = "= 5.16.0"`:

```text
python scripts/test-management-modules.py --module EntraDiagnosticSettings --module SecuritySentinel --work-dir <new-external-directory> --provider-lockfile <temporary-5.16.0-lockfile>
```

## Changelog — next global release

- Add opt-in tenant Entra diagnostics with explicit categories and simultaneous
  existing destinations, suitable for a reviewed declarative adoption.
- Clarify that `SecuritySentinel.connectors.entra_id` enables Identity Protection
  alerts and does not configure Entra diagnostic log categories.
