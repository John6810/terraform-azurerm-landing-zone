# ManagedHsmKeys

Manage RSA-HSM keys in an **existing, activated Azure Managed HSM** using
`azurerm_key_vault_managed_hardware_security_module_key.this[<map-key>]`.
An empty `keys` map creates no resources. This module owns keys only: the caller
owns the provider configuration, backend, HSM lifecycle/security domain, network
and local HSM RBAC. It neither provisions a HSM nor grants permissions.

Requires Terraform **>= 1.12.0** and AzureRM **~> 5.0**. The initial contract is
verified against **AzureRM 4.80.0**, including its provider schema and source.
The caller retains its provider lockfile; this module does not upgrade it.

## Inputs

| Name | Type | Default | Contract |
| --- | --- | --- | --- |
| `managed_hsm_id` | `string` | Required | Non-null ARM ID of the existing HSM, using the same validation as `ManagedHsmRoleAssignments`. Passed through without changing its casing. Not a data-plane URI. |
| `keys` | `map(object(...))` | `{}` | Non-null map; explicit null uses the empty default. Stable map keys determine Terraform addresses independently of Azure key names. |

Each `keys` entry requires all four attributes:

| Attribute | Type | Contract |
| --- | --- | --- |
| `name` | `string` | 1-127 ASCII letters, digits or hyphens; unique within the map ignoring case. Existing names elsewhere in the HSM are not discovered or automatically adopted. |
| `key_size` | `number` | **2048 or 3072 bits**, the RSA-HSM sizes documented for Power Platform. `key_type` is always `RSA-HSM`. |
| `key_opts` | `set(string)` | Nonempty set of case-sensitive operations: `decrypt`, `encrypt`, `sign`, `unwrapKey`, `verify`, `wrapKey`, `import`. Null members are rejected. Passed without adding operations, sorted before assignment; AzureRM models this attribute as a set. |
| `expiration_date` | `string` | Required, caller-owned UTC RFC 3339 timestamp at whole-second precision, e.g. `2028-12-16T23:59:59Z`. No null, offset or fractional seconds. This canonical form matches AzureRM's readback and avoids a representation-only date difference. |

The module validates the timestamp, not its distance from the current time.
The caller must select an appropriate future expiry and renew it deliberately.
No timestamp is calculated from the apply time and no rotation is initiated.

## Outputs

Both outputs preserve the input map keys:

| Output | AzureRM attribute | Meaning |
| --- | --- | --- |
| `versionless_ids` | `id` | Data-plane key URI, e.g. `https://hsm-example.managedhsm.azure.net/keys/cmk-example-prod`. Used for import; does not pin a version. |
| `versioned_ids` | `versioned_id` | Exact key version URI reported by the provider, e.g. the same URI followed by `/11111111111111111111111111111111`. Compare these during adoption. |

Neither output is an ARM resource ID. Unlike `KeyVault-Key`, this resource's
primary `id` is **versionless**. An external rotation can change `versioned_ids`
on refresh because the provider reads the latest key version.

## Terragrunt usage

See [the complete example](examples/terragrunt.hcl). Replace the SHA with the
published full commit and retain the consumer's existing provider/backend setup:

```hcl
terraform {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/ManagedHsmKeys?ref=<FULL_COMMIT_SHA>"
}

dependency "hsm" {
  config_path = "../HSM"
}

inputs = {
  managed_hsm_id = dependency.hsm.outputs.hsm_id
  keys = {
    for environment in ["prod", "nprd"] : environment => {
      name            = "cmk-example-${environment}"
      key_size        = 3072
      key_opts        = ["unwrapKey", "wrapKey"]
      expiration_date = "2028-12-16T23:59:59Z"
    }
  }
}
```

These names and dates are fictional examples, not an operational inventory.
For Terraform composition use `source = "../ManagedHsmKeys"` and the same inputs.

## Access and key lifecycle

Plan/refresh/import require connectivity to the HSM data-plane endpoint and
sufficient **LOCAL HSM RBAC** for key reads. Create/update require the appropriate
local key-management permissions. Azure Owner/Contributor on the ARM HSM does
not grant this access. Configure authentication and private DNS/network reachability
in the existing consumer units; this module performs no access bootstrap.

AzureRM 4.80.0 marks changes to `name`, `managed_hsm_id`, `key_type` and `key_size`
as replacement operations. `prevent_destroy = true` blocks their replacement
and removal of individual entries while this resource declaration remains.
It is not an Azure resource lock and cannot protect a resource after the entire
module/resource declaration has been removed or against out-of-band deletion.

AzureRM 4.80.0 reads and updates the **latest** version (an empty version selector
in `GetKey`/`UpdateKey`). Updating expiration uses the update API; this module
does not explicitly create a new version or configure automatic rotation.
After external rotation, a subsequent apply can reapply the configured fixed
expiry to the new latest version. Review the versioned URI and the intended
future date before applying; there is no `ignore_changes` hiding this behavior.

The provider creates/updates an enabled key and sets `enabled = true` in its
update request. This first version of the module does not manage a configurable
enabled state, tags, not-before dates or rotation policies. The provider schema
does not expose `enabled`, so independently verify that the existing keys are
enabled; a clean Terraform plan cannot confirm this. An existing nonempty
`not_before_date` omitted from configuration triggers replacement in 4.80.0,
which this module's destruction guard blocks. Such a key is outside this initial
adoption contract: stop and extend the contract explicitly instead of clearing
the date. Existing tags may also cause an update; stop on unexpected differences.
Do not disable, expire, purge, rotate or recreate a key to
make its plan match. Power Platform needs an active, unexpired usable key;
expiry can make encrypted environments unavailable.

## Adopting existing keys

Adoption is performed by the consuming repository, never by these offline tests.
First inventory the existing names, sizes, operations, expiry and both forms of
URI using the consumer's authorized process. Configure inputs to match and keep
the existing provider version/features. Never apply a key creation over an
existing key merely to attach it to Terraform.

When this module is the **direct Terragrunt source**, the destination addresses
have no extra `module.*` prefix:

```text
azurerm_key_vault_managed_hardware_security_module_key.this["prod"]
azurerm_key_vault_managed_hardware_security_module_key.this["nprd"]
```

AzureRM **4.80.0 imports the versionless key URI**, not the ARM HSM ID and not a
URI containing a key version. A declarative Terraform import in the consumer's
root configuration can use:

```hcl
import {
  to = azurerm_key_vault_managed_hardware_security_module_key.this["prod"]
  id = "https://hsm-example.managedhsm.azure.net/keys/cmk-example-prod"
}
```

Repeat for `nprd` with its own URI. For a module nested in a Terraform root, prefix
the destination with the actual module address. The importing identity still
needs data-plane reads; importing alone does not prove that the next plan is safe.

- **Same state:** move an existing resource of this same AzureRM type to its new
  address with a consumer-owned `moved` block or a reviewed state address move.
  Retain the key URI and match all attributes. A `KeyVault-Key` resource is a
  different resource type/service and cannot be converted into a Managed HSM key
  by moving its address.
- **Different states/Terragrunt units:** a `moved` block alone cannot transfer
  ownership between backends. Freeze concurrent runs, back up both states using
  the consumer's approved process, release the source binding **without destroying
  the Azure key**, then import the versionless URI into the destination. Update
  the source configuration so it cannot recreate the binding or key. Coordinate
  the sequence so no two active units manage the same key and neither plans a
  deletion. This module contains no state migration commands or import blocks.

Before completing adoption, run full source/destination consumer plans and
compare the exact **versioned URIs before and after**. Require zero Azure key
creation, replacement or deletion and no unintended attribute updates. If the
latest version changed during the handover, stop and reconcile it explicitly.
Local mocks do not establish a no-op plan for an existing HSM.

## Verification

From this module, with the consumer-compatible provider selected locally:

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate
terraform test
```

Both test files use plan-only runs and mock **all** AzureRM operations. They
cover empty/default maps, two independently addressed keys,
case-preserving IDs, sizes, operations, explicit dates, both output maps,
reordered operations, and invalid names/duplicates,
sizes, operations, timestamps and HSM IDs. The mocked output assertions check
the attribute mapping; they are not evidence of Azure import or API idempotence. Real adoption,
permissions, endpoint reachability and version preservation remain consumer checks.

For additional offline plan/guard checks, capture `terraform test -json -verbose`
to a file outside this module, then run:

```sh
python tests/check_contract.py /tmp/hsm-test.jsonl --work-dir /tmp/hsm-guard-check
```

Use a new scratch directory for each run and optionally pass `--terraform` for
the CI executable. The checker verifies the zero/two-resource plans and runs a
mock-only apply followed by a no-op plan and a deliberately refused removal.
The production `prevent_destroy` remains enabled. The expected refusal also
prevents mock teardown; these are synthetic bindings only, never Azure keys.

## References

- [Microsoft: RSA-HSM keys for Power Platform](https://learn.microsoft.com/en-us/power-platform/admin/customer-managed-key#create-rsa-hsm-keys)
- [Microsoft: key object names and identifiers](https://learn.microsoft.com/en-us/azure/key-vault/general/about-keys-secrets-certificates)
- [Microsoft: Managed HSM local access control](https://learn.microsoft.com/en-us/azure/key-vault/managed-hsm/access-control)
- [AzureRM 4.80.0: resource and import](https://registry.terraform.io/providers/hashicorp/azurerm/4.80.0/docs/resources/key_vault_managed_hardware_security_module_key)
- [AzureRM 4.80.0: resource implementation](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.80.0/internal/services/managedhsm/key_vault_managed_hardware_security_module_key_resource.go)

## Changelog - next global release

- Add standalone RSA-HSM key management with stable map addresses, explicit
  expiry, destruction protection, versionless/versioned outputs and an adoption
  guide for existing keys. Existing modules and consumers remain unchanged.
