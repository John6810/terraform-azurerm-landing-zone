# KeyVault-Key

Creates one or more Azure Key Vault keys (RSA, EC, RSA-HSM, EC-HSM) with support for automatic rotation policies, custom expiration dates (default +2 years), and configurable key operations.

## Usage

### Standalone

```hcl
module "key_vault_key" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/KeyVault-Key?ref=v0.2.27"

  keys = {
    cmk_disk = {
      name         = "cmk-disk-encryption"
      key_type     = "RSA"
      key_vault_id = "/subscriptions/.../vaults/kv-api-prod-gwc-apim"
      key_size     = 4096
      key_opts     = ["encrypt", "decrypt", "wrapKey", "unwrapKey"]

      rotation_policy = {
        expire_after         = "P2Y"
        notify_before_expiry = "P30D"
        automatic = {
          time_after_creation = "P1Y"
        }
      }
    }
  }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/KeyVault-Key"
}

inputs = {
  keys = {
    etcd = {
      name         = "aks-etcd-key"
      key_vault_id = dependency.kv.outputs.key_vault_id
      key_type     = "RSA"
      key_size     = 2048
      key_opts     = ["encrypt", "decrypt", "wrapKey", "unwrapKey"]

      rotation_policy = {
        expire_after         = "P2Y"
        notify_before_expiry = "P30D"
        automatic = {
          time_after_creation = "P1Y"
        }
      }
    }
  }
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| keys | Map of Key Vault keys to create with their configuration | `map(object({...}))` | -- | Yes |

### Key Object

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| name | `string` | Yes | Key name |
| key_vault_id | `string` | Yes | Full Key Vault resource ID |
| key_type | `string` | Yes | `RSA`, `EC`, `RSA-HSM`, or `EC-HSM`. **HSM types (RSA-HSM, EC-HSM) require the target Key Vault to have `sku_name = "premium"` (FIPS 140-2 Level 3).** Setting RSA-HSM/EC-HSM against a Standard tier KV results in an ARM error at apply. |
| key_size | `number` | RSA only | `2048`, `3072`, or `4096` |
| curve | `string` | EC only | `P-256`, `P-384`, `P-521`, or `P-256K` |
| key_opts | `list(string)` | No | Key operations (default: all) |
| not_before_date | `string` | No | UTC datetime `Y-m-dTH:M:SZ` |
| expiration_date | `string` | No | UTC datetime (default: +2 years from module's first apply timestamp). **Important**: timestamp is FROZEN at first creation. For new keys added to an existing deployment, ALWAYS set this explicitly. |
| rotation_manages_expiration | `bool` | No | Default `false` (explicit null also selects false). With true, use `expiration_date` at creation, then preserve Azure's observed expiration. Requires `rotation_policy.expire_after`; uses the separate `rotation_managed` resource address. |
| tags | `map(string)` | No | Key-specific tags |
| rotation_policy | `object` | No | Rotation config (ISO 8601 durations) |

### Rotation Policy Object

| Field | Type | Description |
|-------|------|-------------|
| expire_after | `string` | ISO 8601 duration (e.g. `P2Y`) |
| notify_before_expiry | `string` | ISO 8601 duration (e.g. `P30D`) |
| automatic.time_after_creation | `string` | Auto-rotate after creation (e.g. `P1Y`) |
| automatic.time_before_expiry | `string` | Auto-rotate before expiry |

## Notes

### Default expiration and time_static singleton

When `expiration_date` is omitted, the module computes a default of `+2 years from the module's first apply timestamp` (via a module-level `time_static`). This timestamp is FROZEN at first creation. If you add a NEW key to `var.keys` long after the initial deploy (e.g. 18 months later), that new key will inherit the OLD base — expiring sooner than 2y from its actual creation.

**For new keys added to an existing deployment, ALWAYS set `expiration_date` explicitly.**

### Let rotation manage expiration after creation

For a new IN key, set **`keys["cmk_disk"].rotation_manages_expiration = true`**
from its first plan. Supply an explicit, reviewed future initial expiration:

```hcl
keys = {
  cmk_disk = {
    name                       = "key-palo-in-disk-encryption"
    key_vault_id               = dependency.vault.outputs.id
    key_type                   = "RSA"
    key_size                   = 4096
    key_opts                   = ["wrapKey", "unwrapKey"]
    expiration_date            = var.initial_expiration_date # Caller-supplied UTC date.
    rotation_manages_expiration = true
    rotation_policy = {
      expire_after         = "P90D"
      notify_before_expiry = "P30D"
      automatic            = { time_after_creation = "P30D" }
    }
  }
}
```

This example shows the input object; resolve the vault dependency and initial
date in the caller. The initial date and the lifetime of future versions are
separate: `expire_after = "P90D"` applies to newly rotated versions, not to the
current version. P30D after creation leaves a scheduled 60-day margin before
those new versions expire. Enabling the policy does not prove that rotation or
DES adoption has already succeeded.

The opt-in resource ignores **only `expiration_date`** after creation. Terraform
still supplies that date on initial creation and manages rotation policy,
operations, tags, key type/size and other configured fields. Once the key exists,
changing this initial-date input has no effect, including before its first
rotation. Manual expiration drift is also left to Azure. This mode is not an
initial-expiration adoption mechanism for an existing key; the new IN key should
be created directly in this mode. If the date is omitted, the same frozen
module-level default described above applies at creation.

Terraform lifecycle settings are static, requiring two resource addresses:

| Mode | Relative resource address |
| --- | --- |
| Omitted, false or null | `azurerm_key_vault_key.this["cmk_disk"]` |
| True | `azurerm_key_vault_key.rotation_managed["cmk_disk"]` |

Existing consumers keep their addresses, expiry management and output shapes.
Both modes can coexist under different map keys in one call. There is no
automatic move between modes: toggling this flag for an existing key would plan
a deletion/creation unless a separately reviewed declarative address migration
is supplied. Do not apply such a plan or recreate an existing key to change
ownership. Creating a new key requires no state migration. Consumers choose
their own module revision and adoption plan.

#### AzureRM 4.81 behavior and operational limits

The reviewed [AzureRM 4.81 implementation](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.81.0/internal/services/keyvault/key_vault_key_resource.go)
reads the key with an empty version in `resourceKeyVaultKeyRead`, then stores the
latest version's `expiration_date`. The default module consequently plans to
restore its fixed initial date after rotation; the opt-in lifecycle preserves
the freshly observed expiration instead. A policy/tag/operation change remains
an in-place update with that observed expiration retained in its plan.

`resourceKeyVaultKeyUpdate` also addresses the latest version and includes the
planned expiration even when another property caused the update. Therefore a
rotation **between refresh/plan and apply** can still expose a stale-date race
in this provider. Use a fresh consumer plan immediately before an approved
update; do not reuse a saved plan across a rotation. Review the version/expiry
and DES adoption afterwards. This module does not provide an atomic version
condition or claim to eliminate that provider limitation.

AzureRM 4.81 keeps `version` and the versioned ID derived from its tracked state
ID even while reading the newest key attributes. `ids` and `versions` expose
those provider values; they are not evidence of the latest Azure version or DES
adoption. `versionless_ids` retains the stable key URI for supporting consumers.
All output maps, including the newly exposed `versions`, use the original keys
from `var.keys` across both modes.

The caller supplies private DNS/connectivity and the key/rotation-policy
permissions needed by its deployment identity. This module adds no RBAC or
access policy. Prepare `KV/PE/DNS -> key/rotation -> DES/key permissions -> VM`,
monitor rotation and verify the DES's adopted version. Retain older versions
until consumers and retained data no longer need them; never expire, disable or
delete a version still used by the DES. No rotation, deletion or Azure deployment
is performed by this module change.

Reference: [Microsoft Key Vault rotation policy, new-version expiry and permissions](https://learn.microsoft.com/azure/key-vault/keys/how-to-configure-key-rotation).

## Outputs

| Name | Description |
|------|-------------|
| keys | Full azurerm_key_vault_key resources by map key |
| ids | Versioned Key IDs |
| versionless_ids | Versionless Key IDs (for CMK auto-rotation consumers) |
| names | Map of key names |
| versions | Map of provider-reported versions; see AzureRM 4.81 tracking limitation above |

## Verification

Keep all eight existing mocked scenarios. Ten additional scenarios cover opt-in
creation, the inherited initial date, false/null defaults, mixed modes, policy,
operations and tags, an absent rotation lifetime, and an empty map. Native
AzureRM 4.81.0 tests separately verify that a rotated key is neither replaced nor
reset to the initial expiration, and that other changes remain visible.

After backend-free initialization, run `terraform fmt -check`,
`terraform validate` and capture `terraform test -json -verbose`. From this
module directory, compare with the unchanged module's baseline test log:

```text
python tests/check_rotation_expiration.py <baseline-test-log> <current-test-log> --terraform <terraform-binary>
```

The reader compares historical resources/outputs and runs nine native provider
checks with synthetic local state, fake CLI responses and a rejecting proxy.
Provider init can download packages; plans perform no refresh, outbound request
or apply. These tests do not access consumer state or prove live rotation timing,
permissions or DES adoption. Platform retains the real-plan and operational
verification steps. Provider constraints remain unchanged.

## Changelog — next global release

- Add opt-in per-key `rotation_manages_expiration`, preserving the initial
  creation date while leaving subsequent expiration management to Azure. Keep
  legacy addresses/defaults and other managed key fields, merge both modes into
  existing outputs, and expose provider-reported `versions`. Document the new
  address, creation-only ownership and AzureRM 4.81 refresh/update limitations.
