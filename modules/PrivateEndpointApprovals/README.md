# PrivateEndpointApprovals

Approve explicitly selected Storage/ADX private endpoint connections, with
optional Grafana network synchronization. Requires Terraform >= 1.12 and AzAPI
~> 2.10, configured by the caller. Empty `connections` (default) performs no
reads or updates. Maps must use stable caller keys, not discovered connection IDs.

Each `connections` entry needs a plan-known `selector` (`physical`, `adf` or
`grafana`), `target_type` (`storage` or `kusto`) and its
matching `target_resource_id`. Supply exactly one selector:

* `physical_private_endpoint_id`: exact Microsoft.Network/privateEndpoints ID.
* `adf_managed_private_endpoint_id`: exact ADF managed endpoint ID. The module
  reads the service-returned `properties.resourceId`, never the target's ID or
  ADF MPE logical ID. This field is used by the existing Management integration
  but absent from the published 2018-06-01 response schema. If Azure omits it,
  the module fails; supply a verified physical PE ID explicitly instead.
* `grafana`: `{ resource_id, physical_endpoint_name, group_id, request_message,
  refresh_after_approval }`. Supports Kusto `cluster`. All selector fields must
  match, including the message; refresh defaults to false.

`description` defaults to `Approved by Terraform` for physical/ADF selectors.
Grafana approvals preserve `request_message` as the description so the next
lookup retains the same exact selector. Already-approved matching connections
are still recognized. Zero/multiple matches are errors, with no wildcard or
"all Pending" approval behavior. All list results are checked against the
explicit target scope before patching only the connection state.

Refresh uses the documented `refreshManagedPrivateEndpoints` action after the
associated approval. It runs once on creation and again when that approval
changes, not on every plan. Changing the action's own configuration, including
`locks`, can also execute it again. When there is no existing refresh action in
state, leave refresh disabled unless synchronization is needed. When adopting
an existing action, preserve its enabled flag, address and configuration.
Removing a patch/action from state does not revoke approval or undo a refresh.

## Preserve operation locks during adoption

| Input | Type | Default | Behavior |
|---|---|---|---|
| `serialize_operations` | Non-nullable `bool` | `true` | Lock each approval's target and each refresh's Grafana resource. With `false`, omit `locks` (`null`) on both resources. Explicit null for this input uses the default (`true`). |

For existing tracked approvals/actions whose locks are unset (`null`), set:

```hcl
serialize_operations = false
```

This omits `locks`, preserving their unset metadata when adopting their existing
state with `moved` blocks. `null` and `[]` are not interchangeable for AzAPI
adoption: a `null -> []` metadata change can produce an update even with
identical `resource_id` and `body`. Addresses,
exact selectors, approval bodies, `depends_on` and
the Grafana approval-change trigger remain unchanged. Preserve Terragrunt's
existing serialization between units when opting out of these AzAPI locks.

Changing `locks` on an existing tracked operation can trigger an Azure request
even when the approval body is identical. Do not assume an ADX approval replay
is idempotent: an already approved connection may reject another approval.
Changing populated locks to `null` can also trigger a request; inspect each
operation's existing metadata and plan separately. Changing
approval locks can also trigger Grafana's refresh through `replace_triggered_by`,
and changing the refresh action's own locks can replay that action.

This option avoids lock drift only when it matches the existing state; it does
not suppress other planned changes or guarantee a no-op consumer plan. Recheck
the real plan after adoption. It does not make an AzAPI update/action absent
from state importable, and creating a new tracker can issue a new request.
Do not temporarily change an Approved connection to Pending/Rejected to force
another approval. Mock tests verify planned attributes, not Azure replay safety;
the consumer's actual plan is required to assess adoption without replay.

Outputs: `connection_ids` and `grafana_sync_ids`, keyed by the caller keys.
ADF outputs from FinOpsHub can be passed directly as `connections`. Grafana
outputs provide names/targets/messages for its explicit selector. The API does
not publish Grafana's physical PE ID; the existing exact-name convention remains
a documented integration dependency and fails closed if Azure changes it.

Tests mock all AzAPI calls, including absent/ambiguous/wrong-scope selectors.
See [Management adoption](../../docs/management-module-adoption.md) for transfers.

Sources: [ADF endpoint API](https://learn.microsoft.com/rest/api/datafactory/managed-private-endpoints/get?view=rest-datafactory-2018-06-01),
[Grafana endpoint API](https://learn.microsoft.com/rest/api/managed-grafana/managed-private-endpoints/get?view=rest-managed-grafana-2025-08-01),
[Grafana synchronization](https://learn.microsoft.com/azure/managed-grafana/tutorial-mpe-oss-prometheus#connect-with-a-managed-private-endpoint),
[AzAPI update resource](https://github.com/Azure/terraform-provider-azapi/blob/v2.13.0/docs/resources/update_resource.md),
[AzAPI resource action](https://github.com/Azure/terraform-provider-azapi/blob/v2.13.0/docs/resources/resource_action.md).
