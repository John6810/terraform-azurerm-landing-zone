# DomainServices

Deploys a **Microsoft Entra Domain Services** managed domain (`Microsoft.AAD/domainServices`) — managed AD DS (domain-join, LDAP, Kerberos/NTLM, group policy) with **no domain controllers to run**. One managed domain + optional Resource Lock. **User Forest** mode.

The module owns the `azurerm_active_directory_domain_service` resource, its optional lock, and an opt-in ARM update tracker for LDAP security. It does **not** create the tenant-level prerequisites — those are out-of-band (see below).

## Out-of-band prerequisites (NOT managed here)

Provision these once, before applying the module ([tutorial](https://learn.microsoft.com/entra/identity/domain-services/tutorial-create-instance)):

1. **Resource Provider** — register `Microsoft.AAD` on the target subscription.
2. **Service Principal** — the *Domain Controller Services* published app (`2565bd9d-da50-47d4-8b85-4c97f669dc36`) must have a service principal in the tenant (create manually — it doesn't exist by default).
3. **Group** — an *AAD DC Administrators* security group in Entra ID.
4. **Password hashes** — cloud users must reset their password; hybrid tenants must enable legacy hash sync in Entra Connect (so NTLM/Kerberos hashes exist).
5. **Networking** — the replica subnet needs an NSG allowing `AzureActiveDirectoryDomainServices` inbound (443/5986), plus LDAPS (636) if `secure_ldap` is enabled.

## Naming

Via the [`Naming`](../Naming/) submodule with the house prefix `aadds-`: `aadds-{acronym}-{env}-{region}-{workload}` (workload default `domain`) → e.g. **`aadds-idt-prod-gwc-domain`**. Set `name` to override. `domain_name` is a separate DNS value (the actual AD domain FQDN).

## Security posture (hardened by default)

Defaults follow Microsoft's [Harden a managed domain](https://learn.microsoft.com/entra/identity/domain-services/secure-your-domain): **Kerberos armoring ON**; **NTLM v1, TLS 1.0, Kerberos RC4 OFF**; **NTLM password sync OFF**; Kerberos password sync ON (required for auth). Override via `var.security`.

## Usage

```hcl
module "aadds" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/DomainServices?ref=v0.3.0"

  subscription_acronym = "idt"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "domain"

  location            = "germanywestcentral"
  resource_group_name = azurerm_resource_group.aadds.name

  domain_name       = "aadds.contoso.example"   # replace with a routable custom domain you own
  sku               = "Standard"
  replica_subnet_id = module.network.subnet_ids["snet-aadds"]

  notifications = {
    additional_recipients = ["identity-ops@contoso.example"]
  }

  # optional LDAPS (sensitive)
  secure_ldap = {
    pfx_certificate          = filebase64("${path.module}/ldaps.pfx")
    pfx_certificate_password = var.ldaps_pfx_password
    external_access_enabled  = false
  }

  lock = { kind = "CanNotDelete" }
  tags = { Environment = "Production" }
}

# Point the VNet DNS at the managed domain controllers
# resource "azurerm_virtual_network_dns_servers" "aadds" {
#   virtual_network_id = module.network.vnet_id
#   dns_servers        = module.aadds.domain_controller_ip_addresses
# }
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/DomainServices"
}

inputs = {
  subscription_acronym = include.sub.locals.subscription_acronym
  environment          = include.root.inputs.environment
  region_code          = include.root.inputs.region_code
  location             = include.root.inputs.location
  resource_group_name  = dependency.rg.outputs.name
  domain_name          = "aadds.contoso.example"
  replica_subnet_id    = dependency.network.outputs.subnet_ids["snet-aadds"]
  tags                 = include.root.inputs.common_tags
}
```

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `name` | `string` | `null` | Explicit name override. Null = derived `aadds-…`. |
| `subscription_acronym` | `string` | `null` | Naming component (required unless `name` set). |
| `environment` | `string` | `null` | Environment (`prod`/`nprd`). |
| `region_code` | `string` | `null` | Region short code (e.g. `gwc`). |
| `workload` | `string` | `"domain"` | Naming suffix segment. |
| `location` | `string` | — (required) | Azure region. |
| `resource_group_name` | `string` | — (required) | RG hosting the managed domain. |
| `domain_name` | `string` | — (required) | AD domain FQDN. Leading label ≤ 15 chars (NetBIOS); use a custom routable domain, not `*.onmicrosoft.com`. ForceNew. |
| `replica_subnet_id` | `string` | — (required) | Subnet ARM ID for the initial replica set. ForceNew. |
| `sku` | `string` | `"Standard"` | `Standard` / `Enterprise` / `Premium`. |
| `domain_configuration_type` | `string` | `"FullySynced"` | `FullySynced` / `ResourceTrusting`. ForceNew. |
| `filtered_sync_enabled` | `bool` | `false` | Group-based scoped sync. |
| `notifications` | `object` | `{}` | `additional_recipients`, `notify_dc_admins` (true), `notify_global_admins` (true). |
| `security` | `object` | hardened | See *Security posture*. |
| `secure_ldap` | `object` (sensitive) | `null` | LDAPS: `pfx_certificate` (base64 PFX), `pfx_certificate_password`, `external_access_enabled` (false). |
| `secure_ldap_key_vault` | `object` (references only) | `null` | Exclusive alternative: vault ARM ID, secret name, immutable version, `enabled` (true), `external_access_enabled` (false). |
| `lock` | `object({ kind, name })` | `null` | Optional CanNotDelete/ReadOnly lock (on top of `prevent_destroy`). |
| `tags` | `map(string)` | `{}` | Tags. |

## Outputs

| Name | Description |
|------|-------------|
| `id` | Historical composite Terraform ID, including `/initialReplicaSetId/<guid>`. Preserved for compatibility. |
| `resource_id` | Canonical domain ARM ID, without the replica-set suffix. Use for ARM operations and lock scopes. |
| `name` | Managed domain resource name. |
| `domain_name` | DNS domain name. |
| `deployment_id` | Unique deployment ID. |
| `initial_replica_set_id` | Initial replica set ID. |
| `domain_controller_ip_addresses` | DC IPs of the initial replica set — point the VNet custom DNS at these. |
| `lock_ids` | Map of lock IDs (empty when `lock` is null). |

## Notes

- **`prevent_destroy = true`** on the resource — a managed domain holds directory state and password hashes; destruction is irreversible. Removing it requires a module fork.
- **ForceNew** fields: `domain_name`, `replica_subnet_id`, `domain_configuration_type` (and `name`, `location`, `resource_group_name`).
- **Provisioning is slow** — Azure takes ~1 hour to stand up the managed domain (provider create timeout is 3 h).

## Testing

`tests/basic.tftest.hcl` — plan-time, `mock_provider "azurerm"`: slug naming, hardened security defaults, optional LDAPS, optional lock, and validators (NetBIOS label length, FQDN, sku, subnet id). Run: `terraform init -backend=false && terraform test`.

The complete suite contains 43 plan-only mock scenarios, including LDAP security,
both LDAPS sources, explicit versions, binary base64, sensitivity, invalid inputs
and a deferred secret read. All certificate/password-shaped fixtures are public,
synthetic values; no real PFX or password is used.

From a full repository checkout, run the native provider comparison separately:

```sh
terraform -chdir=modules/DomainServices fmt -check -recursive
terraform -chdir=modules/DomainServices init -backend=false
terraform -chdir=modules/DomainServices validate
terraform -chdir=modules/DomainServices test
python modules/DomainServices/tests/native_contract.py --terraform /path/to/terraform
```

The native helper compares against Identity revision
`6139656883e1982498859e0766f5ce8b69682807` bundled under `tests/fixtures/native-baseline`, using the selected AzureRM 5.x
provider and the same lockfile in both temporary copies.
It creates synthetic state, stubs only the secret read, disables refresh and
rejects all outbound plan requests. Five cases cover default/direct compatibility,
unchanged direct input, adoption of the same payload, and a new secret version.
It never applies or reads consumer state. Optionally pass
`--initialized-module /path/to/initialized/DomainServices` to reuse downloaded
providers on the same filesystem. CI uses Terraform 1.12.2.
These checks do not prove certificate validity or live Azure installation;
Platform must review its real plan and perform client acceptance checks.

## Optional LDAP signing and channel binding

The provider's `id` is composite:
`<domain-ARM-id>/initialReplicaSetId/<guid>`. AzureRM exposes the canonical ARM
ID separately as `resource_id` (available throughout the supported 4.x range).
The module exposes both outputs and uses the native `resource_id` for the LDAP
update and the management lock. The historical `id` output, domain resource
address, FQDN and replica set are unchanged. No string parsing is required.
The mock suite explicitly supplies a composite `id` and a distinct canonical
`resource_id` and checks both ARM consumers, including the lock with LDAP off.
Review any lock-scope correction in the real consumer plan before adoption.

```hcl
security = {
  ldap_signing_enabled         = true
  ldap_channel_binding_enabled = true
  # Keep the consumer's existing native security and sync settings here.
}
```

Both attributes are optional booleans with a `null` default. Null omits that
property from management; `true` sends `Enabled`, `false` sends `Disabled`.
With both null, no `azapi_update_resource.ldap_security` instance exists.
The seven existing native security defaults, domain FQDN, replica set, subnet,
resource address and lifecycle protection are unchanged.

AzureRM 4.81.0 exposes neither attribute. The extension uses AzAPI `~> 2.10`
and the stable [`Microsoft.AAD/domainServices@2022-12-01` schema](https://learn.microsoft.com/azure/templates/microsoft.aad/2022-12-01/domainservices).
Only `ldapSigning` and/or `channelBinding` appear in its configured body.
**AzAPI update is a GET/recursive merge/PUT**, not a bare PATCH: omitted nested
security properties are retained from the GET response. Native AzureRM remains
the owner of its seven security attributes. When AzureRM updates the domain,
`replace_triggered_by` replaces only the AzAPI tracker and reapplies opted-in
settings afterward. Its delete operation sends no Azure delete request. Returning
a setting to null stops managing it; it does not restore its previous value.

The deployment principal needs ARM read/write access to the domain (for example,
Domain Services Contributor). Microsoft's [hardening guide](https://learn.microsoft.com/entra/identity/domain-services/secure-your-domain)
also lists the Entra prerequisites for administering security settings. This
module grants no permissions. Allow the service time to propagate security
changes and validate authentication before introducing consumers; completion of
an ARM operation does not replace client acceptance testing. Confirm LDAP clients
support signing and, for SASL over TLS, channel binding; legacy unsigned or
incompatible clients may stop authenticating. Do not relax the existing
NTLM/TLS/RC4 or password-sync settings to work around client incompatibility.

`tests/ldap_security.tftest.hcl` covers default/null omission, both protections,
each property independently, explicit disablement, preserved native settings
and target IDs. These plan-only mocks check the contract, not live Azure update
or client behavior. See the [Identity adoption guide](../../docs/identity-module-adoption.md).

## LDAPS from an immutable Key Vault secret version

Keep `secure_ldap` for existing direct-input consumers, or set the optional
`secure_ldap_key_vault` reference object. The two sources are mutually exclusive.
The new input defaults to null and adds no data read or LDAPS configuration
unless explicitly selected. Existing resources, outputs and provider constraints
are unchanged.

```hcl
secure_ldap_key_vault = {
  key_vault_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-identity/providers/Microsoft.KeyVault/vaults/kv-example-ldaps"
  secret_name             = "aadds-ldaps-pfx"
  secret_version          = "11111111111111111111111111111111" # Replace with an existing immutable version.
  enabled                 = true  # default
  external_access_enabled = false # default: private LDAPS
}
```

The IDs above are fictional. The exact type is:

```hcl
object({
  key_vault_id            = string
  secret_name             = string
  secret_version          = string
  enabled                 = optional(bool, true)
  external_access_enabled = optional(bool, false)
})
```

The vault ARM ID and secret name are validated. The version must be an explicit
32-character hexadecimal Key Vault version; null, empty, versionless and
`latest` references fail validation. Terraform uses
`data.azurerm_key_vault_secret.secure_ldap[0]` with that exact version.
No vault, secret, certificate or role is created. Terragrunt supplies references
and booleans only; no `run_cmd`, CLI lookup or secret decryption belongs in its
HCL rendering.

### Atomic payload and failure behavior

The selected secret must contain one JSON object with these required fields:

| Field | Type and requirement |
| --- | --- |
| `pfx_certificate` | Nonempty string containing the base64-encoded binary PFX |
| `pfx_certificate_password` | Nonempty string containing its matching password |

Both fields come from the same secret version. Values are never returned in a
module output. JSON decoding and the effective configuration remain sensitive.
Custom validation errors are generic and do not interpolate either value.
Malformed JSON, missing fields, null/non-string values, empty fields and malformed
base64 stop the plan. A failed Key Vault read also propagates as a plan failure;
there is no fallback to null configuration, to the direct source, or to another
secret version.

Base64 is checked syntactically without decoding PFX bytes as UTF-8. CR/LF
formatting is accepted by the encoding check; the original value is passed
through. This does not validate PKCS#12 cryptography, the private key, SANs,
chain, password match or certificate lifetime. Validate those before publishing
the secret; Azure validates the certificate when installing it. Microsoft
requires a PFX containing the private key and certificate chain, exported using
TripleDES-SHA1. This requirement concerns the PFX container, not the TLS cipher
used by LDAP clients. No cryptographic tool or external script runs in the module.

Source selection depends on the reference object being present, never on the
secret value. The data read and PFX/password may remain unknown in the first
plan; the existing domain still has exactly one configured LDAPS block.

### Runner permissions, private access and state

Every plan/apply/drift runner must be able to read the selected secret version.
For an RBAC-enabled vault, use an appropriate narrowly scoped secret-read role,
such as Key Vault Secrets User; for an access-policy vault, secret Get is
required. AzureRM must also resolve vault metadata, so the runner needs the
corresponding ARM read access. The module grants no permissions or administrator
role. The vault must be in the AzureRM provider's subscription; configure the
consumer's provider context correctly.

Private DNS resolution, connectivity to the vault's private endpoint over
HTTPS, endpoint approval, routes and network filtering must work from every
runner. A resource plan or scheduled drift check needs this access even when
no certificate update is intended. Public access is not enabled by this module.

**Key Vault protects the source; it does not keep the PFX or its password out of
Terraform plans/state.** The data source's raw JSON value and AzureRM's persistent
LDAPS attributes contain them. `sensitive` masks ordinary CLI display; it does
not encrypt saved plans, state files, JSON output or debug logs. Protect the
backend, state history/backups and saved plans with encryption and restricted
access. Do not publish them as unrestricted pipeline artifacts or enable verbose
provider logging for these values. An ephemeral value cannot be substituted for
the persistent AzureRM attributes.

Azure does not return the original PFX/password on a domain read; AzureRM retains
those fields from state. Refresh therefore does not reconstruct the configured
private bundle from Azure. The module exports neither the bundle nor a reversible
encoding of it.

### Adoption and controlled rotation

1. Prepare the private Identity vault, runner access and atomic secret outside
   this module. Keep the consumer's existing naming, replica subnet, lock,
   security/signing/channel-binding and synchronization settings.
2. Select the immutable version and remove the direct `secure_ldap` input in
   the same configuration change. Review a real plan before deployment.
3. Venafi publishes each replacement as a new atomic secret version. Publishing
   alone does not update Domain Services; change `secret_version` explicitly
   and review the resulting certificate/password update.
4. Verify certificate installation, expiry and private client connectivity.
   Keep prior versions according to the consumer's controlled rollback policy;
   this module does not delete or disable any version.

The native AzureRM 4.81.0 schema does not force replacement for the LDAPS
certificate/password. Offline checks cover an unchanged direct configuration,
adoption of the same payload through Key Vault, and a changed version with
only the certificate/password updated. The domain, replica set and lock remain
at the same addresses. If signing/channel-binding management is already opted
in, the **existing** `ldap_security.tf` behavior reasserts those settings after
a native domain update through its update tracker; this file is unchanged.

References:
[Microsoft LDAPS requirements](https://learn.microsoft.com/en-us/entra/identity/domain-services/tutorial-configure-ldaps),
[Key Vault identifiers](https://learn.microsoft.com/en-us/azure/key-vault/general/about-keys-secrets-certificates),
[AzureRM secret data source](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/key_vault_secret),
[Terraform sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data).

## Changelog — next global release

- Add an opt-in immutable Key Vault secret source for the existing LDAPS block; preserve direct-input behavior, resource addresses, providers and outputs.
- Validate the atomic JSON payload with generic errors and preserve sensitivity; no CLI, secret creation, role grant or automatic latest-version selection.

- Add opt-in LDAP signing and channel binding without changing existing defaults.
- Use the canonical ARM `resource_id` for LDAP updates and domain locks; retain the historical composite `id` output.
