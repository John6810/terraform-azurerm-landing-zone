# SubscriptionFeatures

Manage explicitly named, subscription-scoped Azure feature registrations with
AzAPI. The module owns only
`Microsoft.Features/featureProviders/subscriptionFeatureRegistrations@2021-07-01`.
It creates no resource group, network, role, public IP, gateway or WAF policy.
It does not manage a resource provider or register a global provider list.

Keep this owner in a subscription foundation unit, separate from regional WAF
resources. Destroying or changing a regional WAF must not unregister its feature.
Vnet, WafStack and ApplicationGatewayManaged require no changes for this module.

## Inputs and provider contract

| Input | Type | Default / validation |
| --- | --- | --- |
| `subscription_id` | `string`, non-null | Required explicit UUID, without braces, spaces or an ARM path |
| `features` | `map(object({ provider_namespace = string, feature_name = string }))`, non-null | `{}`; only supplied entries are managed. Explicit null uses the empty default |

Keys are stable, plan-known Terraform identifiers using letters, digits,
underscores and hyphens. A key must start with a letter or digit. Namespaces
contain dot-separated alphanumeric labels starting with letters; feature names
use letters, digits, periods, underscores or hyphens. Nulls, empty names, paths
and duplicate namespace/name pairs (ignoring case) fail validation. Preserve
keys across upgrades: changing a key is an address change, not a new display name.

The module requires Terraform >=1.12 and AzAPI `~>2.10`; verification uses
Terraform 1.12.2 and AzAPI 2.13.0. No existing provider constraints are changed.
**Configure the caller's AzAPI provider with `skip_provider_registration = true`.**
AzAPI otherwise defaults to automatic resource-provider registration on qualifying
errors. A child module cannot inspect that provider setting. This is a required
part of the consumption contract, not a guarantee inferred from resource syntax.
No registration command, provisioner, token-bearing shell argument or provider
configuration is embedded in this child module.

```hcl
provider "azapi" {
  subscription_id             = "00000000-0000-0000-0000-000000000000"
  skip_provider_registration = true
}

module "subscription_features" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/SubscriptionFeatures?ref=<published-sha>"

  subscription_id = "00000000-0000-0000-0000-000000000000"
  features = {
    appgw-network-isolation = {
      provider_namespace = "Microsoft.Network"
      feature_name       = "EnableApplicationGatewayNetworkIsolation"
    }
  }
}
```

All IDs in this document are fictional. The resource parent is
`/subscriptions/<subscription_id>/providers/Microsoft.Features/featureProviders/<provider_namespace>`;
its name is exactly `feature_name`. The only configured body property is
`properties.state = "Registered"`. Approval fields, Microsoft descriptions,
registration/release dates and portal metadata are never written by the module.
Embedded schema validation stays enabled; the native provider accepts this type.

The deployment identity needs ARM access to
`Microsoft.Features/featureProviders/subscriptionFeatureRegistrations/read` and
`Microsoft.Features/featureProviders/subscriptionFeatureRegistrations/write`
at the appropriate subscription scope. A narrowly scoped custom role can avoid
delete/unregister and unrelated provider registration permissions. This module
grants no permissions. Microsoft.Features must already be available in the
subscription; resolve missing-provider/access prerequisites separately rather
than enabling automatic registration here.

## Import an existing object, including NotRegistered

An unregistered feature can already have an ARM registration object. Check its
exact ID before adoption. AzAPI checks for an existing object on creation and
requires import when one exists; `NotRegistered` does not mean absent.

For a direct module source, such as a Terragrunt unit, the stable address is:

```text
azapi_resource.this["appgw-network-isolation"]
```

With the wrapper above, Platform can prepare this declarative import:

```hcl
import {
  to = module.subscription_features.azapi_resource.this["appgw-network-isolation"]
  id = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Features/featureProviders/Microsoft.Network/subscriptionFeatureRegistrations/EnableApplicationGatewayNetworkIsolation?api-version=2021-07-01"
}
```

Omit the wrapper prefix for a direct module source. The query selects the API
version for the initial import GET; the registration's resource ID itself has
no query string. Do not substitute the legacy
`Microsoft.Features/providers/<namespace>/features/<name>` ID shape.

For an imported `NotRegistered` object, the desired body differs from the read
body. AzAPI marks its computed `output` unknown for the planned in-place update.
The readiness postcondition is therefore deferred until after the write and
final GET. It does not prohibit the operation needed to register the feature.
An unknown `all_registered` in this plan is not readiness. Review the import
and update together; no feature replacement is expected. After registration
and reconciliation, the next plan must be stable.

## Asynchronous registration and readiness

The API can return HTTP 200 with `state = Pending`. A successful PUT or Terraform
`depends_on` alone does not establish readiness. For the Application Gateway
network-isolation feature, Microsoft documents up to 30 minutes from Registering
to Registered.

AzAPI 2.13.0 handles ARM long-running-operation protocols, then GETs the resource
and stores its response in `output`. Its configurable `retry` matches **errors**;
it has no success-response predicate that polls this API's `properties.state`.
The module therefore uses the explicit-failure fallback, with no fixed sleep:

1. Request `Registered` for the named feature only.
2. Read the actual response through `response_export_values = ["properties.state"]`.
3. Require that actual state to equal `Registered` in a **resource postcondition**.
   Missing or any other state fails the run and blocks dependent graph nodes.

Create/update ARM operations are bounded to 30 minutes and reads to 5 minutes.
**These are HTTP/LRO limits, not a verified 30-minute business-state poll.**
If the final GET is Registering/Pending, failure can be immediate. Do not add
retry expressions for invented errors to disguise a successful non-ready response.

AzAPI persists its resource ID/output after a successful write and final GET;
Terraform's failed postcondition does not undo that registration. Keep that state.
Provider/network failures before state persistence are different: inspect the
actual object and saved state before recovery; do not assume every failed call
persisted an ID. No unregister/rollback operation is attempted by this module.

| Observed state | Meaning and response |
| --- | --- |
| `Registered` | Ready for the requested feature; require a fresh successful foundation run |
| `Registering` | Transition in progress; keep dependents blocked and inspect status using read-only checks |
| `Pending` | May require approval; inspect the actual `approvalType` and service guidance. `ApprovalRequired` needs the service's approval process, not repeated registration |
| `NotRegistered`, `Unregistered` | Not ready; import an existing object if needed and review the requested in-place registration |
| `Unregistering` | Conflicting transition; resolve ownership/intervention before proceeding |
| `NotSpecified`, missing or unexpected state | Not ready; investigate the response and permissions |

After a non-ready response, retain the registration and block Network-NVA/WAF.
Use read-only inspection of the same API/object or Azure portal to observe its
state. For network isolation, investigate with the service owner if it does not
complete within the documented 30-minute window; Pending with approval required
needs human intervention. Never move a connection/feature to another state,
taint, destroy, unregister, reimport or re-register Microsoft.Network to force
progress. General feature-registration guidance sometimes suggests provider
re-registration; that operation is deliberately outside this module's contract.

Once Azure reports Registered, produce and review a **fresh normal plan**, then
apply that reviewed result in the consumer to reconcile outputs/state. A normal
plan while still Pending/Registering can propose another `Registered` update;
it is not a reason to keep applying. A refresh-only plan may fail the readiness
check while the feature is not ready. Preserve the failed run's diagnostic and
the existing backend state; do not run dependent units independently to bypass it.

## Outputs and downstream use

| Output | Meaning |
| --- | --- |
| `feature_ids` | Map of registration IDs using the same stable keys |
| `feature_states` | Map of **observed Azure response states**, never copied from the desired body; a missing response state is null |
| `all_registered` | All requested response states are Registered; unknown while a write's response is unknown |

For an empty request map, ID/state maps are empty and `all_registered = true`
(there are no requested registrations). This does not establish that any
particular feature is enabled: callers must request and check their required key.
The example consumer requires `feature_states["appgw-network-isolation"]` to be
Registered as well as `all_registered` after a successful foundation run.

Failed runs are not valid readiness evidence. Terraform/Terragrunt can retain
older outputs in the backend, so do not accept cached outputs from an earlier
successful run after a failure or use dependency-error overrides. A successful
fresh foundation run and its current states gate subnet delegation/gateway work.
Keep the dependency direction foundation -> Network-NVA -> WAF, without a cycle.
This module adds no subnet delegation; the existing Vnet module already supports it.

## Protection and abandoning ownership

`prevent_destroy = true` blocks removing a key, setting the map empty, targeted
destruction and replacements while the resource configuration remains present.
It is a Terraform guard, not an Azure lock. **Removing the entire module block
also removes that guard**; do not simply delete the owning configuration.
Keeping delete/unregister permissions out of the deployment identity provides
an independent operational protection.

To stop managing all registrations in this owner without unregistering them,
replace the calling module block with a reviewed Terraform `removed` block:

```hcl
removed {
  from = module.subscription_features
  lifecycle {
    destroy = false
  }
}
```

Keep the existing backend and provider configuration for this operation. The
plan must show **forget / no longer managed**, with no Delete, Unregistered body
or replacement. Only the consumer applies this reviewed state-only change.
Remove stale downstream output references and establish the next owner/checks
before proceeding. For a direct module-source unit, use a reviewed configuration
containing `removed { from = azapi_resource.this ... }` with `destroy = false`
instead of deleting the Terragrunt directory/backend. This repository performs
no consumer-state editing. Never substitute `terraform destroy` for abandonment.

## Verification and limitations

```sh
terraform -chdir=modules/SubscriptionFeatures init -backend=false
terraform -chdir=modules/SubscriptionFeatures fmt -check -recursive
terraform -chdir=modules/SubscriptionFeatures validate
python modules/SubscriptionFeatures/tests/check_contract.py --terraform /path/to/terraform
```

CI executes this gate when SubscriptionFeatures changes. It contains 24 mock
scenarios, including two entirely mocked lifecycle applies: a non-ready response
retains its resource with the actual Registering output, exports no usable
success, and is forgotten through `destroy = false` for safe test cleanup.
The remaining mocks check defaults, exact target/body, multiple features,
invalid inputs and all non-ready/missing response states.

Twelve native AzAPI 2.13.0 plan scenarios verify the embedded schema, empty
composition, non-ready adoption, deferred readiness, stable Registered state,
destroy protection and state-only abandonment. Synthetic imported-state plans
disable only the provider's optional remote no-op comparison; **schema validation
remains enabled**. Linux CI additionally uses the real import protocol against
a GET-only loopback HTTPS fixture, with the default no-op comparison enabled:
an existing NotRegistered/AutoApproval object must plan one in-place update.
Its test TLS certificate is temporary and trusted only by the child process;
no system trust setting changes. Windows runs the synthetic-state cases and
leaves this transport check to Linux CI.

Fake credentials, a rejecting outbound proxy and temporary synthetic state keep
tests offline. No actual Azure request, consumer state, real apply or unregister
is used. These tests do not prove Azure's live timing, approval, RBAC or feature
availability. Platform's import/real plan and fresh Registered read are the
acceptance evidence for its subscription.

## Changelog — next global release

- Add opt-in SubscriptionFeatures with exact subscription feature ownership,
  response-based readiness, import support and deletion protection.
- Add offline schema/adoption/lifecycle checks and document asynchronous failure,
  recovery and abandonment without unregistering a feature or resource provider.

## References

- [Application Gateway network isolation and registration delay](https://learn.microsoft.com/en-us/azure/application-gateway/application-gateway-private-deployment)
- [ARM and Terraform schema, API 2021-07-01](https://learn.microsoft.com/en-us/azure/templates/microsoft.features/2021-07-01/featureproviders/subscriptionfeatureregistrations)
- [Create or Update API and states](https://learn.microsoft.com/en-us/rest/api/resources/subscription-feature-registrations/create-or-update?view=rest-resources-2021-07-01)
- [Feature approvals](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/preview-features)
- [Microsoft.Features permissions](https://learn.microsoft.com/en-us/azure/role-based-access-control/permissions/management-and-governance#microsoftfeatures)
- [AzAPI 2.13.0 resource behavior](https://github.com/Azure/terraform-provider-azapi/blob/v2.13.0/internal/services/azapi_resource.go)
- [Terraform resource postconditions](https://developer.hashicorp.com/terraform/language/expressions/custom-conditions#preconditions-and-postconditions)
- [Terraform remove without destroying](https://developer.hashicorp.com/terraform/language/resources/syntax#removing-resources)
