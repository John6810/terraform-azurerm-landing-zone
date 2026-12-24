# PaloInStack

Composes the existing private IN foundation and optional Palo Alto appliances in
one Terraform root, suitable for a single Terragrunt `Palo-IN` directory/state.
It creates no resources of its own: the five child modules retain their resource
implementations. The existing PaloCluster composition and internal encryption mode are
unchanged.

| Module address | Source | Contract |
| --- | --- | --- |
| `module.vault` | `../KeyVaultStack` | Private RBAC vault, PE and DNS group; public access disabled, purge protection enabled |
| `module.access` | `../RbacAssignments` | Exactly `in_keys` / `in_secrets`, assigned to the supplied deployer at vault scope |
| `module.key` | `../KeyVault-Key` | Exactly `disk`, RSA 2048, `rotation_manages_expiration = true` |
| `module.des` | `../DiskEncryptionSet` | SystemAssigned identity, customer-key encryption, automatic rotation and its vault-scoped key grant |
| `module.appliances[0]` | `../PaloCluster` | Optional VM/NIC/initial secret/public facade; external DES/vault, no internal encryption or ILB |

`deploy_appliances` defaults to **false**, including an explicit null. Supply
the foundation inputs, adopt it, and review a real plan with no Azure changes.
Changing the flag to true then adds appliances. The four foundation calls have
no count/for_each and no additional stack-level Naming/time resources.

## Inputs

All inputs are typed. Child-module validations still run; the stack additionally
requires an explicit vault name, a nonempty DNS-zone list, the existing
`Deny`/`AzureServices` ACL contract, a deployer object-ID GUID, an explicit initial
key expiration, and appliance configuration when enabled.

| Input | Type / default | Purpose |
| --- | --- | --- |
| `subscription_acronym` | required string | Naming segment |
| `environment` | required string | Naming segment |
| `region_code` | required string | Naming segment |
| `location` | required string | Common Azure region |
| `resource_group_name` | required string | Existing RG, owned outside this stack |
| `tenant_id` | string, null | Vault tenant; null uses the child provider lookup |
| `tags` | map(string), `{}` | Preserve the previous common tags in full |
| `vault` | required object | Name, PE subnet and DNS zones plus optional settings below |
| `deployer_object_id` | required string | Deploying service principal object ID |
| `access_descriptions` | object, historical descriptions | Exact `in_keys` / `in_secrets` descriptions; changing them can replace grants |
| `key` | required object | Key name and initial expiration, optional policy/operations/tags |
| `des` | object, `{}` | Optional explicit name, workload and tags |
| `deploy_appliances` | non-nullable bool, false | Enable `module.appliances[0]` |
| `appliances` | object, null | Required only when enabled |

`vault` fields:

- Required: `name`, `subnet_id`, `private_dns_zone_ids`.
- Naming: `workload` defaults to `in`; `kv_suffix` defaults to null. The existing
  KeyVaultStack derives the PE name from these and the common naming segments.
- `sku_name` defaults to `standard`, `soft_delete_retention_days` to 90.
- `pe_private_ip_address` and `pe_custom_network_interface_name` default to null.
  Leaving the IP null preserves dynamic allocation and any existing observed IP.
- `network_acls` defaults to `{ default_action = "Deny", bypass = "AzureServices" }`,
  with optional empty `ip_rules` and `subnet_ids` lists.
- `tags` defaults to `{}` and overrides common tags. The child modules retain
  their original `CreatedOn` ownership and time addresses.

The vault always uses RBAC, public access disabled, purge protection enabled,
and false for the three legacy deployment/disk-encryption access switches.
`assign_rbac_to_current_user` stays false and no human admin group is added.

`key` requires `name` and `expiration_date`. Optional fields are
`not_before_date` (null), `key_opts` (encrypt/decrypt/wrapKey/unwrapKey), `tags`
(`{}`), and `rotation_policy`. The default policy is P90D validity, P30D
notification and `automatic.time_after_creation = "P30D"`. A custom policy has
`expire_after`, optional `notify_before_expiry` (P30D), and `automatic` with
exactly one of `time_after_creation` / `time_before_expiry`, validated by the
existing KeyVault-Key module. RSA 2048 and rotation-owned expiration are fixed.

`des` supports `name` (null), `workload` (`palo-in`) and `tags` (`{}`). A null
name uses the existing DiskEncryptionSet Naming module. Its identity, encryption
type and rotation mode are fixed; the key URI is taken from
`module.key.versionless_ids["disk"]`. The DES child creates its existing
`Key Vault Crypto Service Encryption User` grant with its original description.

`appliances` requires `subnet_mgmt_id`, `subnet_untrust_id`, `subnet_trust_id`,
`firewalls`, `vm_image` and `panos_version`. Each firewall entry contains
`mgmt_ip`, `untrust_ip`, `trust_ip` and optional `zone`. Image fields are
`publisher`, `offer`, `sku`, `version`; specify the reviewed image explicitly.
Optional fields:

| Field | Default |
| --- | --- |
| `workload` | `palo-in` |
| `vm_size` | `Standard_D8s_v4` |
| `admin_username` | `panadmin` |
| `admin_ssh_public_key` | null generates/stores the initial password; a supplied public key selects SSH-only authentication |
| `accept_marketplace_agreement` | false |
| `os_disk_storage_account_type` / `os_disk_size_gb` | `Premium_LRS` / 80 |
| `encryption_at_host_enabled` / `accelerated_networking` | true / true |
| `enable_boot_diagnostics` / `boot_diagnostics_storage_uri` | true / null |
| `external_load_balancer` | null |
| `tags` | `{}`, overrides common tags |

The optional facade follows [PaloCluster](../PaloCluster/README.md): explicit
`name`, `public_ip_name`, TCP `probe.port` (interval 5, threshold 2 by default),
and `rules = {}` by default. Each explicit rule has `protocol` (Tcp/Udp),
`frontend_port`, `backend_port`. Public HA ports are rejected; incoming rules
disable outbound SNAT and no outbound/NAT rule is added. The Standard static PIP
uses zones 1/2/3; only this invocation's untrust NICs join the backend pool.

## Synthetic composition example

The committed [fixture](tests/fixtures/platform.json) demonstrates four child
contracts using fictional names, addresses and identifiers. It contains no real
state or credentials. Adapt inputs and tags in the consumer repository.

```hcl
subscription_acronym = "net"
environment          = "prod"
region_code          = "gwc"
location             = "germanywestcentral"
resource_group_name  = dependency.rg.outputs.names["palo-in"]
tenant_id            = include.sub.locals.tenant_id
deployer_object_id   = dependency.deploy_identity.outputs.service_principal_object_id
tags = merge(include.root.inputs.common_tags, {
  Subscription = include.sub.locals.subscription_name
  Workload     = "palo-in"
})
vault = {
  name                             = "kv-net-prod-gwc-in"
  subnet_id                        = dependency.network_shared.outputs.subnet_ids["pe"]
  pe_custom_network_interface_name = "nic-net-prod-gwc-kv-in"
  private_dns_zone_ids             = local.existing_vault_dns_zone_ids
}
key = {
  name            = "key-palo-in-disk-encryption"
  expiration_date = "2027-01-20T00:00:00Z" # Existing initial input; preserve on adoption.
}
des               = { name = "des-net-prod-gwc-palo-in" }
deploy_appliances = false
```

Resolve dependency/local expressions in the consumer. After foundation adoption,
supply the appliance object with management, untrust and trust subnets. The
following addresses are fictional; allocate suitable free addresses in the
target network and review the true-flag plan separately:

| Firewall | Management | Untrust | Trust | Zone |
| --- | --- | --- | --- | --- |
| `in-01` | `10.64.200.10` | `10.64.200.26` | `10.64.200.43` | 1 |
| `in-02` | `10.64.200.11` | `10.64.200.27` | `10.64.200.44` | 2 |

Choose the PAN-OS version, Marketplace image, VM size, probe and facade rules
for the target consumer. This composition creates no subnet, NSG, route, PAN-OS
rule, bootstrap script or generic Azure extension. Inbound firewalls remain
independent instances managed by the consumer's Panorama/Strata platform;
the module does not configure session synchronization.

## Dependency order and private initialization

```mermaid
flowchart LR
  V[Vault + PE + DNS group] --> A[Vault-scoped deployer grants]
  A --> K[Disk key + rotation]
  K --> D[SystemAssigned DES]
  D --> G[DES key-access grant]
  G --> P[Appliances + initial secret + optional facade]
  A --> P
```

The module-level dependencies include the **whole** vault stack and DES module,
not only their IDs. Key creation waits for the PE/DNS group and both deployer
grants. Appliance creation waits for the DES's key grant and Secrets Officer.
No public-access workaround or broad RBAC grant is used.

The vault ARM ID used as input to the children is derived from the inherited
provider's subscription, the caller's RG and the same explicit vault name.
This keeps existing child count/for_each decisions based on `ID != null` known
before creation. It does not look up or create a second vault; the complete
module dependencies retain creation ordering. Use the same correctly scoped
provider configuration for the stack and its children.

The private forge agent must have network reachability and DNS forwarding/VNet
links for the existing private zone. The vault FQDN must resolve to its PE IP
from that agent. The caller supplies the ARM permissions to create the foundation
and its three vault-scoped grants. Completing an RBAC or DNS write does not
guarantee immediate data-plane propagation: allow propagation, refresh the
deployment identity's authentication when needed, then produce a fresh plan and
retry the failed stage. Do not open the vault temporarily, grant subscription
administrator rights, edit state to bypass failure, or replace a key/DES/VM.

The key retains the [rotation-expiration contract](../KeyVault-Key/README.md):
the initial date is used at creation, while later observed expirations are
preserved. AzureRM 4.81 can still race with a rotation between plan and apply
when another key property changes; do not reuse a saved plan across rotation.
Verify the DES's adopted key version operationally before retiring old versions.
No password, private key or VM object is exported by this stack.

## Adoption ownership

The consumer owns the transfer between backends. Preserve **every** existing child
address and value, including Naming/random/time resources, and add only:

| Example source state | Prefix |
| --- | --- |
| `example-vault.tfstate` | `module.vault.` |
| `example-access.tfstate` | `module.access.` |
| `example-key.tfstate` | `module.key.` |
| `example-des.tfstate` | `module.des.` |

Examples: `azurerm_role_assignment.identities["in_keys"]` becomes
`module.access.azurerm_role_assignment.identities["in_keys"]`, and
`azurerm_key_vault_key.rotation_managed["disk"]` becomes
`module.key.azurerm_key_vault_key.rotation_managed["disk"]`. Keep the DES child
grant at `module.des.module.key_access["this"].azurerm_role_assignment.this`.
Existing child historical moved blocks are unchanged; this stack adds no moved
blocks for transferring ownership between states and provides no JSON-state
merging utility.

Keep `deploy_appliances = false` until the consumer has transferred ownership,
disabled the previous units as competing owners, and inspected a real plan with
no foundation changes. Then enable appliances and require only additions under
`module.appliances[0]`. Tests here use synthetic fixtures and cannot certify the
contents of the real states. Setting the flag back to false after VM creation
requests removal; it is not a migration. Existing VM `prevent_destroy` remains
active, as do the child vault's destruction protection and all appliance guards.

## Outputs

| Outputs | Shape |
| --- | --- |
| `key_vault_id`, `key_vault_uri` | Vault ID/URI |
| `private_endpoint_id`, `private_endpoint_ip` | Vault PE ID/IP |
| `access_role_assignment_ids` | Map keyed `in_keys` / `in_secrets` |
| `key_versionless_id` | Stable disk-key URI |
| `disk_encryption_set_id`, `des_principal_id`, `des_role_assignment_id` | DES ID, system principal and grant ID |
| `vm_ids`, `vm_names` | Maps keyed by firewall |
| `mgmt_nic_ids`, `untrust_nic_ids`, `trust_nic_ids` | NIC ID maps |
| `mgmt_private_ips`, `untrust_private_ips`, `trust_private_ips` | NIC IP maps |
| `mgmt_ip_configuration_names`, `untrust_ip_configuration_names`, `trust_ip_configuration_names` | IP configuration name maps |
| `external_public_ip_id`, `external_public_ip_address` | Facade IP ID/address |
| `external_load_balancer_id`, `external_backend_pool_id` | Facade LB/pool IDs |
| `external_load_balancer_rule_ids` | Map keyed by explicit rule names |

Disabled appliance maps are empty, disabled facade scalar outputs are null.
Foundation outputs remain available with either flag value. Other modules using
the DES should depend on `des_role_assignment_id` as well as consuming its ID.

## Verification

This module requires Terraform >=1.12, AzureRM ~>5.0,
AzureAD ~>3.8, AzAPI ~>2.0 (the current dependency graph requires ~>2.10),
time >=0.9 and random >=3.0. Assembly tests use mock providers. The native
adoption check reports the AzureRM version selected for the stack. From this module directory:

```text
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
terraform test -json -verbose > assembly.jsonl
terraform providers schema -json > schema.json
terraform graph -type=plan > graph.dot
python tests/check_assembly.py assembly.jsonl schema.json graph.dot
python tests/check_adoption.py --terraform <terraform-binary>
```

Use a temporary copy for logs/provider caches. On Windows, Terraform 1.12's test
module cache may require creating `.terraform/modules/test.tests` before init.
The 15 mock scenarios cover independent old calls, foundation-only, null/false
behavior, two zonal VMs with/without facade, empty/explicit rules, unknown IDs for
fresh private creation, missing appliance input rejection and generated DES
naming. The plan reader checks exact prefix mappings, unchanged foundation
configuration, allowed appliance additions, safe outputs and graph reachability.

The native fixture constructs new synthetic state from a native creation plan
using only committed dummy inputs. It reads no consumer state and
merges no source states. It checks foundation adoption, a renewed key, a past
initial expiration and a policy change after rotation. Time anchors deliberately
have distinct values. Init can download providers/Naming; plans use fake CLI
responses, `-refresh=false`, disabled Terraform update checks and a rejecting
proxy. No apply or Azure deployment is performed.

### Security scan coverage

The repository's Checkov baseline adds nine exact resource/check entries for the
new nested addresses, without adding a global skip:

- Six `CKV_TF_1` entries refer to the unchanged child Naming dependency already
  accepted by the repository; its source/version is not modified by this stack.
- Three `CKV2_AZURE_32` entries are cross-module graph attribution limits: the
  stack's vault and standalone vault fixture have a PE, while the appliances'
  internal vault is disabled. `check_assembly.py` independently verifies the
  private/RBAC/purge settings, the PE's exact vault target and DNS-zone IDs, and
  the complete resource allowlist, including no appliance-internal vault.

Run the normal repository regression gate from the repository root:

```text
checkov --directory modules/ --config-file .checkov.yaml --baseline .checkov.baseline --framework terraform --compact
```

References: [Key Vault private DNS diagnostics](https://learn.microsoft.com/azure/key-vault/general/private-link-diagnostics),
[Azure RBAC troubleshooting](https://learn.microsoft.com/azure/role-based-access-control/troubleshooting),
[Key Vault rotation](https://learn.microsoft.com/azure/key-vault/keys/how-to-configure-key-rotation),
[Managed Disks encryption](https://learn.microsoft.com/azure/virtual-machines/disk-encryption).

## Changelog — next global release

- Add `PaloInStack` with four stable foundation prefixes and opt-in appliances,
  private initialization ordering, preserved grants/rotation ownership and
  nonsensitive outputs. Document the single-state adoption contract and retain
  existing child module implementations unchanged.
