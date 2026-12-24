# GrafanaDashboards

Manage a stable map of dashboard JSON documents separately from Azure Managed
Grafana infrastructure. The caller configures `provider "grafana"` with a known
URL and authentication; this module contains no provider configuration or Azure
resources. Requires Terraform `>= 1.12.0` and the `grafana/grafana` provider
`~> 5.0` (any 5.x release).

| Input | Default | Meaning |
|---|---|---|
| `dashboards` | `{}` | Logical key => JSON string, with unique nonempty UID/title |
| `org_id` | required | Positive organization ID string |
| `folder_uid` | required | Default existing/new folder UID |
| `dashboard_folder_uids` | `{}` | Existing folder UID overrides keyed by entries in `dashboards`; values must be non-null and contain non-whitespace text |
| `manage_folder` | false | Use an external folder, or explicitly own it |
| `folder_title` | null | Required only for a managed folder |

Server `id` and `version` are set to null, other content and UIDs are preserved,
and `overwrite=false`. Output `dashboards` maps keys to ID/UID/URL;
`folder_uid` returns the selected default folder. Managed folders are protected from
deletion while nonempty. There is no implicit existence detection.

```hcl
module "dashboards" {
  source = "../GrafanaDashboards"
  org_id = "1"
  folder_uid = "existing-folder-uid"
  dashboards = { costs = file("costs.json"), rates = file("rates.json") }
}
```

## Upgrading from provider 4.x

In the Terraform root that calls this module, update any Grafana provider
constraint that excludes 5.x. All modules in that root must accept the same
provider version. Run `terraform init -upgrade` and review the changes to
`.terraform.lock.hcl`, including selections for other providers allowed by
their constraints. Run `terraform plan` and check that existing dashboards and
folders retain their addresses and UIDs before committing the lockfile.
Resources already managed at those addresses need no state move or re-import
for this provider upgrade.

## Per-dashboard existing folders

Set `dashboard_folder_uids` when dashboards in the same module must retain
different folders. Keys are the stable `dashboards` map keys, not dashboard
UIDs. Unknown keys and null, empty or whitespace-only folder UIDs are rejected.
Values are passed through unchanged. Unspecified keys use `folder_uid`, or the
managed default folder when `manage_folder = true`.

For Management's existing `20-monitoring/Grafana-Dashboards` unit:

```hcl
folder_uid            = "ffsy2p2y3ruv4a"
dashboard_folder_uids = { credentials = "cfsyal3m0prlsb" }

# Add to the existing dashboards map alongside unchanged costs and rates:
# credentials = file("Grafana/alz-credential-expiry-grafana.json")
```

Keep UID `jol5xt8` in the credentials JSON. Costs and rates retain the FinOps
folder; credentials targets the existing Azure Landing Zone folder. An override
does not create, adopt, delete or rename a folder. `manage_folder` continues to
control only the default folder; `folder_uid` remains required and its output
continues to describe that default, even when overrides are present.

Dashboard addresses remain `grafana_dashboard.this[<stable key>]`. Import the
existing credentials dashboard into `grafana_dashboard.this["credentials"]`
(prefix the address if this module is nested), using its existing organization
and dashboard UID. The v5 provider accepts `org_id:uid` when importing a
dashboard or a folder. The override folder stays externally managed. UID
preservation, id/version cleanup and `overwrite = false` are unchanged. Platform
must perform its declarative import and review the targeted plan before applying changes.

Import an existing default folder before enabling its management. Moving dashboards out of
another state requires an explicit remove-without-destroy/import procedure;
`moved` alone cannot transfer states. Retain the source provider configuration
until its last resource is untracked. See [Management adoption](../../docs/management-module-adoption.md).

Tests: `terraform init -backend=false`, `terraform validate`, `terraform test`.
Tests use a mocked Grafana provider, with no live endpoint or token.
[Dashboard imports](https://github.com/grafana/terraform-provider-grafana/blob/v5.3.0/docs/resources/dashboard.md#import) · [Folder imports](https://github.com/grafana/terraform-provider-grafana/blob/v5.3.0/docs/resources/folder.md#import).
