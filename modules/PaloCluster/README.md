# PaloCluster

Deploys Palo Alto VM-Series firewalls on Azure. The caller supplies an existing resource group (`resource_group_name`). By default, the module creates an internal Standard Load Balancer with HA ports on the trust subnet and zonal VM-Series instances with three NICs each (management access via vWAN / Bastion, without management public IPs). It supports internal or external customer-managed disk encryption, optional Application Insights monitoring, and an opt-in public load balancer for dedicated inbound instances.

## Usage

### Standalone

```hcl
module "palo_rg" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/ResourceGroup?ref=v0.2.25"

  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "palo-edge"
  location             = "germanywestcentral"
  tags                 = { Environment = "Production" }
}

module "palo_cluster" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/PaloCluster?ref=v0.2.25"

  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "palo-edge"
  location             = "germanywestcentral"
  resource_group_name  = module.palo_rg.name

  subnet_mgmt_id    = "/subscriptions/.../subnets/snet-net-prod-gwc-mgmt"
  subnet_untrust_id = "/subscriptions/.../subnets/snet-net-prod-gwc-untrust"
  subnet_trust_id   = "/subscriptions/.../subnets/snet-net-prod-gwc-trust"

  ilb_frontend_ip = "10.64.200.36"

  firewalls = {
    "edge-01" = { mgmt_ip = "10.64.200.4", untrust_ip = "10.64.200.20", trust_ip = "10.64.200.37", zone = "1" }
    "edge-02" = { mgmt_ip = "10.64.200.5", untrust_ip = "10.64.200.21", trust_ip = "10.64.200.38", zone = "2" }
  }

  admin_ssh_public_key   = "ssh-rsa AAAA..."
  enable_disk_encryption = true

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/PaloCluster"
}

inputs = {
  subscription_acronym = include.sub.locals.subscription_acronym
  environment          = include.root.inputs.environment
  region_code          = include.root.inputs.region_code
  workload             = "palo-edge"
  location             = include.root.inputs.location
  resource_group_name  = dependency.palo_rg.outputs.name

  subnet_mgmt_id    = dependency.subnet.outputs.subnet_ids["snet-net-prod-gwc-mgmt"]
  subnet_untrust_id = dependency.subnet.outputs.subnet_ids["snet-net-prod-gwc-untrust"]
  subnet_trust_id   = dependency.subnet.outputs.subnet_ids["snet-net-prod-gwc-trust"]

  ilb_frontend_ip = "10.64.200.36"

  firewalls = {
    "edge-01" = { mgmt_ip = "10.64.200.4", untrust_ip = "10.64.200.20", trust_ip = "10.64.200.37", zone = "1" }
    "edge-02" = { mgmt_ip = "10.64.200.5", untrust_ip = "10.64.200.21", trust_ip = "10.64.200.38", zone = "2" }
  }

  admin_ssh_public_key       = get_env("PALO_SSH_PUBLIC_KEY")
  log_analytics_workspace_id = dependency.law.outputs.id
  tags                       = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |
| azapi | ~> 2.0 |
| time | >= 0.9.0 |
| random | >= 3.0 |

## Inputs

### Dedicated inbound (IN) composition

The default composition uses internal vault/key/DES,
trust ILB and generated-password secret at their existing logical locations.
All VM, NIC, identity, disk, key and secret addresses are retained. The four
ILB singleton addresses gain `[0]` through explicit moves described below.
IN can instead consume an already prepared DES and vault and omit the ILB:

```hcl
# Example for a new dedicated-inbound consumer; review existing consumers separately.
workload            = "palo-in"
resource_group_name = "rg-net-prod-gwc-palo-in"

enable_disk_encryption          = false
external_disk_encryption_set_id = dependency.des.outputs.id
admin_password_key_vault_id     = dependency.vault.outputs.id
create_internal_load_balancer   = false
# ilb_frontend_ip may be omitted/null in this mode.

external_load_balancer = {
  name           = "elb-net-prod-gwc-palo-in-untrust"
  public_ip_name = "pip-net-prod-gwc-palo-in-elb"
  probe          = { port = 8443 } # Explicit TCP listener prepared by the consumer.
  rules          = {}            # No public service mapping yet.
}
# Supply the existing subnet IDs and two zonal firewalls entries as usual.
```

`external_disk_encryption_set_id` is optional/null by default and is accepted
only with `enable_disk_encryption = false`. Every OS disk then references that
DES. The module creates no internal vault, key, DES, DES identity or associated
grants. `disk_encryption_set_id` returns the effective external ID;
`key_vault_id`, `des_identity_principal_id` and `resources.des` remain null
because this invocation owns none of those internal resources. The external
DES's own module remains responsible for its key reference, rotation and rights.
The existing internal DES rotation/adoption implementation is unchanged.

Prepare resources and access in this order, using concrete dependency outputs
from earlier units before planning the VM unit:

```text
RG -> private Key Vault + PE + DNS -> key + rotation -> DES + key access -> VM/NIC
               -> deployer secret-write access -> generated initial password secret
```

The forge agent must resolve and reach the private vault and already have
secret access. The DES identity must already have the required key permissions;
the caller must have the rights needed to attach the DES to the disks. These
prerequisites belong to the consumer. This module does not create the external
vault, PE, DNS, key, DES or their grants, and does not install software in PAN-OS.

For password authentication, `admin_password_key_vault_id` selects the existing
vault receiving the generated initial password. It can also explicitly override
the secret destination while internal encryption is enabled; it does not change
the internal encryption vault. With no override, the historical internal mode
still uses `azurerm_key_vault_secret.admin_password[0]` in its internal vault.
No role is added for the external vault. The initial secret's existing expiration
and value lifecycle rules are retained; this is not an automatic password-rotation
feature. Passwords remain sensitive Terraform/state data and are never outputs.
Protect the consumer state and vault access accordingly.

An explicit `admin_password` keeps its existing behavior and does not create a
generated-password secret. For SSH-only authentication, supply
`admin_ssh_public_key` and leave `admin_password` null: the VM password is null,
password authentication is disabled, and no random password or secret is created.
There is no `coalesce(null, null)` evaluation. The external DES can be used with
either authentication mode.

The public facade is opt-in through `external_load_balancer`; null creates
nothing. Its `name`, `public_ip_name` and TCP `probe.port` are required. Probe
interval defaults to 5 seconds (minimum 5), and threshold defaults to 2 (1–100).
It creates a Standard load balancer, a Standard Static IPv4 public IP in zones
`["1", "2", "3"]`, one backend pool, one TCP probe and associations to **only
this invocation's untrust NICs**. Use a region supporting these zones. Management
NICs never receive public IPs. The frontend exists with `rules = {}`, but no
public service is mapped. IP/LB resources can still incur charges in that stage.

Only add explicit rule entries after preparing the application path, probe,
NSGs and PAN-OS policy. For example, this deliberate mapping can be added later:

```hcl
rules = {
  application_tls = { protocol = "Tcp", frontend_port = 443, backend_port = 8443 }
  application_udp = { protocol = "Udp", frontend_port = 500, backend_port = 500 }
}
```

Map keys are stable Terraform keys and Azure rule names. Protocols are `Tcp`
or `Udp`; frontend ports are 1–65534 and backend ports 1–65535. Each frontend
protocol/port pair must be unique. `All` and port `0` are rejected: public load
balancers do not support HA ports. All incoming rules use
`disable_outbound_snat = true` and floating IP disabled; no outbound rule, inbound
NAT rule or implicit 80/443 mapping is created. The consumer owns explicit egress,
probe access, DNAT/SNAT and symmetric return routing. This does not configure
PAN-OS rules or make an application reachable by itself.

Dedicated-inbound firewalls are independent instances. The consumer manages
them through its Panorama/Strata platform; this module does not configure
PAN-OS session synchronization.
Azure ILB "HA ports" is a load-balancing feature, not PAN-OS HA configuration.
BYOL image defaults, NIC order management/untrust/trust, traffic NIC IP forwarding,
host encryption, extension refusal, VM/DES destroy protection and optional boot
diagnostics are retained. Marketplace acceptance remains an explicit existing
input; license entitlement and appliance configuration are managed by the consumer.

#### ILB address migration and disabled outputs

When a consumer adopts this revision with defaults, Terraform applies these
explicit moves without recreating the existing objects:

| Old relative address | New relative address |
| --- | --- |
| `azurerm_lb.trust` | `azurerm_lb.trust[0]` |
| `azurerm_lb_backend_address_pool.trust` | `azurerm_lb_backend_address_pool.trust[0]` |
| `azurerm_lb_probe.trust` | `azurerm_lb_probe.trust[0]` |
| `azurerm_lb_rule.ha_ports` | `azurerm_lb_rule.ha_ports[0]` |

The trust NIC association keys and `module.ilb_lock` resource addresses do not
change. Existing output values and types are preserved in the enabled mode.
The consumer should review an address-only migration with no resource action.
No manual state edit or import is required for these moves.

With `create_internal_load_balancer = false`, no trust LB, pool, probe, HA rule,
NIC/pool association or ILB lock is created, even if `lock` is supplied.
`ilb_id`, `ilb_frontend_ip`, `ilb_backend_pool_id` and `resources.ilb` are null;
`ilb_lock_ids` is empty. An enabled ILB still requires a non-null frontend IP.
Explicit null for `create_internal_load_balancer` uses its non-nullable true
default. Turning the flag off on an existing deployment requests ILB removal.
Use the disabled mode for a new composition or review removal separately. Turning
off internal encryption on an existing stack is also not a migration strategy:
the existing destroy protections remain active.

NIC ID and IP-configuration-name outputs are maps keyed by `firewalls`, available
with or without an ILB. They contain identifiers/names only, never passwords or
bootstrap data. Public facade scalar outputs are null while disabled and its
rule-ID map is empty while disabled or when no rules are supplied. Review each
consumer's module revision and plan before adopting the new composition.

`tests/inbound.tftest.hcl` covers the IN/legacy modes, SSH and password paths,
explicit public facade and invalid combinations in 18 mocked-provider scenarios.
The full suite retains all 44 earlier scenarios (62 total), checked with
Terraform 1.12.2 and AzureRM 4.80.0. After backend-free init,
`validate` and `terraform test -json -verbose`, these readers provide additional
checks from the module directory:

```text
python tests/check_ilb_migration.py <current-test-log> --terraform <terraform-binary>
python tests/check_inbound_plans.py <old-key-vault-network-test-log> <current-test-log>
```

The first uses the actual four moved blocks and planned ILB settings with native
AzureRM 4.80.0 and newly constructed synthetic state. It proves preservation of
the four ILB objects, two NIC associations, lock and legacy outputs without any
resource action. Provider downloads can occur at init; plans use fake CLI
responses and a rejecting proxy, with no refresh or apply. It never accesses a
consumer state. The second compares complete historical resource/output plans,
checks the exact public resource additions and rejects password outputs. Neither
test proves live Azure permissions, reachability or PAN-OS routing. Each consumer
owns its real plan and operational acceptance checks.

References: [Palo Azure architecture guide, dedicated-inbound pp. 50–57](https://www.paloaltonetworks.com/resources/guides/azure-architecture-guide),
[Palo Azure networking](https://docs.paloaltonetworks.com/vm-series/deployment/public-cloud/set-up-the-vm-series-firewall-on-azure/azure-networking-and-vm-series),
[Managed Disks encryption](https://learn.microsoft.com/azure/virtual-machines/disk-encryption),
[public IP availability zones](https://learn.microsoft.com/azure/virtual-network/ip-services/public-ip-addresses#availability-zone),
[HA-port restrictions](https://learn.microsoft.com/azure/load-balancer/load-balancer-ha-ports-overview#limitations),
[outbound rules and disabling SNAT](https://learn.microsoft.com/azure/load-balancer/outbound-rules).

### PAN-OS extension guard and adoption

Palo Alto [does not support generic Azure VM extensions on VM-Series](https://knowledgebase.paloaltonetworks.com/KCSArticleDetail?id=kA14u0000008UlWCAU).
Policy exemptions prevent automatic extension installation attempts; the module
also enforces `allow_extension_operations = false` to block accidental new
installations. This attribute is no longer in the VM's `ignore_changes`, so a
remote value of true is corrected by an in-place update. Policy exemptions
remain the consumer's responsibility; this module adds no Policy changes.

Before adopting this guard, **remove existing generic extension objects** from
the VMs. Azure permits false only when no extensions are attached; otherwise
the update can be rejected. The consumer orchestrates the separate, isolated
Terraform import and deletion plan for its seven extension objects, without
changing the VM states. This module neither deletes extensions nor installs an
agent or script inside PAN-OS.

Once the extensions are absent, the consumer must review a fresh real plan showing
only `allow_extension_operations: true -> false` on its two existing VMs, with
no replacement or unrelated change, then verify the resulting Azure setting.
Do not replace, reboot or deallocate a VM to adopt this correction. A rejected
update requires checking attached extensions and their removal status, not a
VM lifecycle operation.

`prevent_destroy = true` and `ignore_changes = [source_image_reference]` remain
in place, allowing PAN-OS image upgrades outside Terraform. The existing
`provision_vm_agent = true` ARM flag, both `ImageDefault` patch settings,
addresses, identities, NICs, disks and encryption settings are unchanged. The
provisioning flag is not an instruction to install or upgrade an agent on PAN-OS.
The DES rotation/adoption contract introduced in
`bcbeaafd05d8d36aee712f495bf04150a172d682` is unchanged.

Reference: [Microsoft OSProfile extension-operation prerequisite](https://learn.microsoft.com/javascript/api/@azure/arm-compute/osprofile#@azure-arm-compute-osprofile-allowextensionoperations).

The HA-pair mock test checks the extension guard and retained VM settings. Run
`python tests/check_extension_guard.py --terraform <terraform-binary>` from this
module directory for the native AzureRM 4.80.0 lifecycle regression check. It
reads the actual VM flag/lifecycle and uses two synthetic local VM states:
remote true must plan only two in-place flag updates; already-false VMs must
remain unchanged; restoring the old ignore list must mask the drift. Different
image versions remain ignored throughout. Provider initialization may download
packages; subsequent plans use a rejecting proxy and fake CLI responses, with
no refresh, apply or existing state access. These checks do not prove that live
extension objects have been removed; the consumer must verify that prerequisite.

### Progressive private access to the disk-encryption vault

`kv_public_network_access_enabled` is a non-nullable bool with default `true`;
explicit null also retains true. It is forwarded only to the existing KeyVault
module. Set it to false in the consumer only after private endpoint/DNS access
and every vault consumer have been validated.

```hcl
# Initial stages: existing public access policy remains in effect.
kv_public_network_access_enabled = true

# In a later, reviewed consumer change, use false after private access validation.
```

The ACL default action remains `Deny`, the bypass remains `AzureServices`, and
the configured IP allowlist is preserved. IP allowlist entries do not grant
public access while public network access is disabled. Purge protection, vault
RBAC, DES, UAMI, keys, VM disk references and their resource addresses are
unchanged. The native Key Vault public-access flag supports an in-place update
in AzureRM 4.80.0; it is not a replacement field.

Microsoft lists **Azure Disk Storage configured with a DES** as a trusted service
and documents that the trusted-service bypass can continue with public access
disabled. Those services still require valid authentication and the existing
Key Vault permissions. A forge agent is not granted network access by that DES
bypass: validate its private DNS resolution, connectivity and authorized access
before the public endpoint is disabled. If Network Security Perimeter is used
with **Secure by perimeter**, its rules override that bypass; this option does
not configure a perimeter.

The consumer can use [PrivateEndpoint](../PrivateEndpoint/)'s
`manage_private_dns_zone_group = true` with a null group first, attach DNS later,
then review the public-access change separately. The group is managed outside
PaloCluster. No VM, route, NSG, Palo configuration, identity or permission change
is introduced by this option. Modules performs no Azure deployment; the real
consumer plans and connectivity checks remain the consumer's responsibility.

Reference: [Key Vault trusted services and disabled public access](https://learn.microsoft.com/azure/key-vault/general/overview-vnet-service-endpoints).

### DES key rotation and expiration adoption

Omitting `disk_encryption_key_rotation_policy` (or passing null) retains the
historical policy exactly: new versions expire after `P2Y`, notification is
`P30D` before expiry, and automatic rotation is `P30D` before expiry. The existing
`time_offset.des_key_expiry[0]` still supplies the initial expiration when
`disk_encryption_key_expiration_adoption` is null. Its date is frozen after
creation; `disk_encryption_key_expiration_days` is neither a rolling extension
nor the lifetime of future rotated versions. Existing consumers retain this
behavior, including its limitation after rotation described below.

For an **existing** key, configure both inputs to adopt an explicitly reviewed
future expiration and rotate subsequent versions every 30 days:

```hcl
disk_encryption_key_rotation_policy = {
  expire_after         = "P90D"
  notify_before_expiry = "P30D"
  time_after_creation  = "P30D"
  # time_before_expiry must be omitted/null with this strategy.
}
disk_encryption_key_expiration_adoption = {
  version         = "0123456789abcdef0123456789abcdef" # Replace with observed current version.
  expiration_date = "2027-01-19T00:00:00Z"             # Example only: review a FUTURE date.
}
```

The creation-based schedule leaves 60 days between scheduled rotation and
expiration of each new version. `expire_after` applies to **new** versions;
the explicit adoption date applies to the named current version. Neither input
rotates key material immediately. A version created on 24 February 2026 is
already older than 30 days on 21 October: configuring `P30D` does not demonstrate
that Key Vault has caught up. The consumer must verify that behavior and, if needed,
prepare a separate initial rotation and verify DES adoption.

The policy requires exactly one trigger: `time_after_creation` **or**
`time_before_expiry`. Valid durations are positive whole ISO periods (`PnD`,
`PnM`, `PnY`); composite, zero and negative periods are rejected. Validity must
be at least 28 days, as specified by the Key Vault SDK. Notification
must precede expiry; rotation must be at least seven days after creation and
seven days before expiry. This module additionally requires a minimum 60-day
margin for creation-based rotation. Calendar checks use conservative bounds
(28–31 days per month, 365–366 per year); use days for an exact boundary such as
`P30D`/`P90D`. For example, `P89D` validity with `P30D` creation-based rotation
is rejected. The historical before-expiry default remains unchanged.

#### Existing-version adoption and subsequent plans

1. From the authorized private agent, identify the current version and the
   version actually referenced by the DES. Review enabled status, expiry and
   dependencies before selecting a future expiration. Do not expire a version
   still used by the DES. The example date is not calculated from an old key's
   creation timestamp, and the module never uses `timestamp()` to extend it on
   every apply.
2. Supply the exact 32-character version and explicit UTC date. The opt-in
   metadata read uses ARM `Microsoft.KeyVault/vaults/keys@2024-11-01` to obtain
   the **current** version URI and expiry. For that version the key resource
   receives the explicit date, allowing adoption from no expiration. In the
   examined AzureRM implementation, adding or updating a nonempty expiration
   is an in-place update; removing an existing expiration forces replacement
   and is blocked by the retained `prevent_destroy`.
3. After rotation, **keep the adoption object configured with its original
   version and date**. A different observed version uses its own observed Azure
   expiration, even once the original adoption date is past. Missing version
   metadata, a disabled current version, a later version without expiry, or a
   selected date that is not future blocks the operation. No initial date is
   copied onto a later version. Changing the adoption version explicitly selects
   another version for date management and requires a separate review.
4. Review a fresh consumer plan before activation. Expected changes are the
   existing key's expiration and rotation policy only, with no key, DES or VM
   replacement or permission change. The module retains its addresses, name,
   `time_offset`, DES versionless key reference, automatic DES adoption and
   protections. No import, move, state edit or blanket `ignore_changes` is added.

A custom rotation policy requires the adoption contract when disk encryption
is enabled. It is intentionally an existing-key workflow: create a new cluster
with the historical defaults first, then opt in after observing its key version.
Removing the adoption object returns to the frozen legacy expiration behavior;
do not remove it as post-migration cleanup. Leaving the policy null while
enabling adoption is supported when retaining the historical rotation schedule.

#### Provider behavior and limits

AzureRM 4.77.0 and 4.80.0's `azurerm_key_vault_key` read the **latest** version and also
performs updates against the latest version, even when its state ID contains an
older version. Its `version` attribute can retain that older state-ID version.
An update sends the configured expiration, including updates triggered by other
key attributes. A frozen initial date can therefore overwrite the expiry of a
rotated version. The native AzureRM key data source does not expose expiry;
the opt-in AzAPI **read-only** metadata lookup supplies both current version and
expiry without creating another writer. No key material or secret value is read.

The key rotation observations above refer to the indicated AzureRM 4.x releases.
Review the active key version and expiration in a refreshed AzureRM 5 plan. There is no
version-targeted update or atomic compare-and-set guard in this AzureRM resource.
If another rotation occurs between metadata read and apply, a saved plan may
contain stale metadata. Use a fresh plan, minimize that interval and avoid
applying across a concurrent rotation; re-plan if the observed version changes.
This module cannot guarantee atomic safety for that race. Mock tests verify
the selected attributes, not Azure timing, successful rotation or DES adoption.

The deployment identity needs ARM `Microsoft.KeyVault/vaults/keys/read` for this
metadata lookup, in addition to the existing Key Vault data-plane permissions
and private network access required by AzureRM. Check existing grants; this
change adds no roles, identities, endpoints or permissions. AzAPI `~> 2.0` is
declared, and no metadata read is instantiated for default consumers.

#### Rotation operations and monitoring

`auto_key_rotation_enabled = true` and a valid rotation policy are necessary
configuration, not proof that a usable new version has been adopted. Expiring,
disabling or deleting an active key can cause disk I/O failure and VM shutdown.
Microsoft describes DES adoption within about one hour after rotation; verify
the actual outcome, the DES active key URL and rotation errors, plus the state
of the two VMs and dependent disks, snapshots and images. Alert on failed
rotation and approaching expiry early enough to use the configured margin.
`notify_before_expiry` configures Key Vault's event timing; it does not create
an alert or an Event Grid subscription in this module.

Retain older enabled versions until all dependent encrypted resources and
recovery requirements have been checked. Do not expire, disable or delete the
version still active on the DES. This change performs no rotation command,
version cleanup, VM operation or Azure deployment. Scheduled key rotations may
incur Key Vault rotation charges. The consumer owns activation and operational checks.

Sources: [Key Vault rotation](https://learn.microsoft.com/azure/key-vault/keys/how-to-configure-key-rotation),
[disk encryption and DES rotation](https://learn.microsoft.com/azure/virtual-machines/disk-encryption),
[minimum validity](https://learn.microsoft.com/dotnet/api/azure.security.keyvault.keys.keyrotationpolicy.expiresin),
[ARM current-key metadata schema, Keys_Get](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/keyvault/resource-manager/Microsoft.KeyVault/KeyVault/stable/2024-11-01/keys.json),
[AzureRM 4.80.0 key resource implementation](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.80.0/internal/services/keyvault/key_vault_key_resource.go).

### Input reference

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| subscription_acronym | Subscription acronym (e.g. net) | `string` | -- | Yes |
| environment | Environment (e.g. prod, nprd) | `string` | -- | Yes |
| region_code | Region code (e.g. gwc) | `string` | -- | Yes |
| workload | Workload / cluster name (e.g. palo-edge, palo-in) | `string` | -- | Yes |
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Existing resource group name (caller-provided). v0.2.25+: module no longer creates the RG. | `string` | -- | Yes |
| tags | Tags to assign | `map(string)` | `{}` | No |
| subnet_mgmt_id | Management subnet ID | `string` | -- | Yes |
| subnet_untrust_id | Untrust subnet ID | `string` | -- | Yes |
| subnet_trust_id | Trust subnet ID | `string` | -- | Yes |
| create_internal_load_balancer | Enable the historical trust ILB composition; false for VM/NIC-only IN | `bool` | `true` | No |
| ilb_frontend_ip | Static private IP for the ILB frontend; required when the ILB is enabled | `string` | `null` | Conditional |
| ilb_probe_port | ILB health probe port | `number` | `443` | No |
| ilb_probe_threshold | Consecutive failures before unhealthy | `number` | `2` | No |
| ilb_probe_interval | Health probe interval in seconds | `number` | `5` | No |
| firewalls | Map of firewall instances. Key = name suffix, value = NIC IPs and zone. | `map(object({ mgmt_ip = string, untrust_ip = string, trust_ip = string, zone = optional(string) }))` | -- | Yes |
| vm_size | VM SKU — must be Dsv3+ for encryption_at_host_enabled = true | `string` | `"Standard_DS4_v3"` | No |
| accept_marketplace_agreement | Accept Palo Alto Marketplace agreement (set true on first deploy per subscription) | `bool` | `false` | No |
| vm_image | Palo Alto VM-Series marketplace image | `object({ publisher = string, offer = string, sku = string, version = string })` | Palo Alto defaults | No |
| panos_version | PAN-OS version. Applied as the `PanosVersion` tag on all cluster resources for lifecycle visibility. | `string` | `"11.1.607"` | No |
| admin_username | Admin username for VM-Series instances | `string` | `"panadmin"` | No |
| admin_password | Admin password. Mutually exclusive with admin_ssh_public_key. | `string` | `null` | No |
| admin_ssh_public_key | SSH public key. Mutually exclusive with admin_password. | `string` | `null` | No |
| os_disk_size_gb | OS disk size in GB | `number` | `80` | No |
| os_disk_storage_account_type | OS disk type: Standard_LRS, StandardSSD_LRS, Premium_LRS | `string` | `"Premium_LRS"` | No |
| accelerated_networking | Enable accelerated networking on dataplane NICs | `bool` | `true` | No |
| enable_boot_diagnostics | Enable boot diagnostics for troubleshooting | `bool` | `false` | No |
| boot_diagnostics_storage_uri | Storage account URI for boot diagnostics | `string` | `null` | No |
| enable_disk_encryption | Creates KV + RSA key + DES for CMK disk encryption | `bool` | `true` | No |
| external_disk_encryption_set_id | Existing DES for every OS disk; requires internal encryption disabled | `string` | `null` | No |
| admin_password_key_vault_id | Existing vault for the generated initial password; caller owns access | `string` | `null` | No |
| external_load_balancer | Public Standard facade: explicit names and TCP probe, optional map of TCP/UDP rules; see contract above | `object({ name = string, public_ip_name = string, probe = object({ port = number, interval_in_seconds = optional(number, 5), probe_threshold = optional(number, 2) }), rules = optional(map(object({ protocol = string, frontend_port = number, backend_port = number })), {}) })` | `null` | No |
| disk_encryption_key_expiration_days | Days used by the frozen legacy expiration anchor; not the lifetime of rotated versions. Superseded by adoption while retaining the anchor resource. | `number` | `730` | No |
| disk_encryption_key_rotation_policy | Validity, notification and exactly one automatic trigger; see rotation contract above. Null retains P2Y/P30D before-expiry rotation. | `object({ expire_after = string, notify_before_expiry = string, time_after_creation = optional(string), time_before_expiry = optional(string) })` | `null` | No |
| disk_encryption_key_expiration_adoption | Existing version and explicit future expiration; later versions preserve observed expiry. Keep configured after rotation. | `object({ version = string, expiration_date = string })` | `null` | No |
| kv_admin_principal_ids | Entra ID principal OIDs (users, groups, SPNs) granted Key Vault Administrator on the cluster KV. **Must include every identity that runs `terragrunt apply`** (pipeline SPN OID, local admins). Omitting the deploying identity causes disk encryption key unwrap failures. | `list(string)` | `[]` | No |
| kv_secrets_readers | Entra ID object IDs granted Key Vault Secrets User | `list(string)` | `[]` | No |
| kv_allowed_ips | Public IPs (CIDR /32) allowed to access the KV | `list(string)` | `[]` | No |
| kv_public_network_access_enabled | Public access to the disk-encryption KV. Set false only after private access and consumers are validated. | `bool` | `true` | No |
| lock | Optional management lock on the ILB. `kind`: `"CanNotDelete"` or `"ReadOnly"`. `name`: optional override (defaults to `lock-ilb`). | `object({ kind = string, name = optional(string) })` | `null` | No |
| vwan_bgp_peer_ips | Optional list of vWAN virtual hub router BGP peer IPs (from `module.vwan.virtual_hub_router_ips`). Stored as KV secret when `enable_disk_encryption = true`. | `list(string)` | `null` | No |
| vwan_bgp_peer_asn | Optional vWAN virtual hub router BGP ASN (from `module.vwan.virtual_hub_router_asns`). Typically `65515`. Stored as KV secret when set. | `number` | `null` | No |
| encryption_at_host_enabled | Enables Encryption at Host on VMs (hypervisor-level encryption of temp disk, cache, pagefile). Requires subscription feature `Microsoft.Compute/EncryptionAtHost` registered and a compatible VM SKU (Dsv3+/Dsv4+). | `bool` | `true` | No |
| log_analytics_workspace_id | LAW ID for Application Insights. If null, no APPI. | `string` | `null` | No |
| panos_spn_object_id | PAN-OS SPN object ID for custom AppInsights role | `string` | `null` | No |
| bootstrap_storage_account_name | Bootstrap storage account NAME (not ARM ID). If null, no bootstrap. | `string` | `null` | No |
| bootstrap_share_name | File share name for bootstrap | `string` | `null` | No |
| bootstrap_share_directory | Optional subdirectory within the file share | `string` | `null` | No |
| bootstrap_storage_account_access_key | Bootstrap storage account access key | `string` | `null` | No |
| bootstrap_storage_account_sas_token | SAS token alternative to access key (time-limited; takes precedence if set) | `string` | `null` | No |
| bootstrap_storage_account_use_msi | Use VM System-Assigned MSI for bootstrap SA (PAN-OS 10.2+, no credential in custom_data) | `bool` | `false` | No |

## Outputs

| Name | Description |
|------|-------------|
| resource_group_name | Resource group name (caller-provided passthrough) |
| ilb_id | Internal Load Balancer ID, null when disabled |
| ilb_frontend_ip | Internal Load Balancer frontend IP, null when disabled |
| ilb_backend_pool_id | Internal Load Balancer backend pool ID, null when disabled |
| ilb_lock_ids | Map of ILB Resource Lock IDs (empty when no lock configured or ILB disabled) |
| disk_encryption_set_id | Effective internal or external Disk Encryption Set ID (null if no CMK) |
| key_vault_id | Key Vault ID for disk encryption (null if disabled) |
| des_identity_principal_id | DES managed identity principal ID |
| vm_ids | Map of key => VM ID |
| vm_names | Map of key => VM name |
| mgmt_private_ips | Map of key => management private IP |
| trust_private_ips | Map of firewall key => trust NIC private IP. Use for UDR next-hop or vwan BGP peer wiring. |
| untrust_private_ips | Map of firewall key => untrust NIC private IP. Use for external-facing UDR wiring. |
| mgmt_nic_ids / untrust_nic_ids / trust_nic_ids | NIC ID maps keyed by firewall; no sensitive data |
| mgmt_ip_configuration_names / untrust_ip_configuration_names / trust_ip_configuration_names | Corresponding primary IP-configuration-name maps |
| external_public_ip_id / external_public_ip_address | Public facade PIP ID/address, null while disabled |
| external_load_balancer_id / external_backend_pool_id | Public facade LB/pool IDs, null while disabled |
| external_load_balancer_rule_ids | Rule ID map keyed by explicit rule names, empty by default |
| appinsights_instrumentation_keys | Map of key => APPI instrumentation key (sensitive) |
| appinsights_connection_strings | Map of key => APPI connection string (sensitive) |
| resources | Canonical composite map `{ ilb, vm, des }` for downstream composition (sensitive). `vm` (`id`, `name`, `private_ip_address`, `virtual_machine_id`, `identity`) and `des` (`id`, `name`, `identity`, `key_vault_key_id`) are curated field lists — they omit the provider-deprecated attributes (`vm_agent_platform_updates_enabled` read-only on the VM, `managed_hsm_key_id` on the DES) a raw resource-object output would surface. |

## Breaking changes (v0.2.25)

PaloCluster no longer creates its own resource group. Callers must now supply `resource_group_name` (string, required).

## Breaking changes (v0.2.26)

PaloCluster v0.2.26 is a composition refactor. All Azure resources are preserved — only Terraform state paths change. There is one breaking naming change.

### KV moved block (zero Azure-side change)

The inline `azurerm_key_vault.this` resource has been replaced by `module "kv"` (composed via `../KeyVault`). A `moved {}` block migrates the state path automatically:

```
azurerm_key_vault.this[0]  →  module.kv[0].azurerm_key_vault.this
```

No Azure resource is renamed or destroyed. Callers upgrading from v0.2.25 see only a state migration on the next `terraform plan`.

### ILB rename (BREAKING if using convention naming)

The ILB name now comes from the `../Naming` submodule (slug `lbi-`), replacing the legacy literal-concat pattern (`ilb-`). **If you relied on convention naming (`var.name = null`), the ILB will be renamed in Azure on upgrade** (destroy + recreate of the ILB resource).

To suppress the rename and preserve byte-for-byte compatibility, pin `var.name`:

```hcl
module "palo_cluster" {
  # ...
  name = "ilb-net-prod-gwc-palo-edge-trust"  # legacy name — prevents rename
}
```

### New variables

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `name` | `string` | `null` | ILB name override (pass to suppress ILB rename on upgrade) |
| `lock` | `object({ kind, name? })` | `null` | Management lock on the ILB |
| `vwan_bgp_peer_ips` | `list(string)` | `null` | vwan hub BGP peer IPs — stored as KV secret when set |
| `vwan_bgp_peer_asn` | `number` | `null` | vwan hub BGP ASN — stored as KV secret when set |

## Breaking changes (v0.2.73)

### Removed: keyless `moved` blocks for `module.kv_admin` and `module.kv_secrets_reader`

These two `moved {}` blocks have been removed because both modules are `for_each`-keyed by caller-supplied principal OIDs. A static `moved` block cannot enumerate dynamic, caller-controlled keys — Terraform would silently ignore or mis-apply it.

Callers who deployed with a version prior to v0.2.73 and have existing state at the **bare** address (before the composition) must run a manual state migration **once** per principal OID:

**`module.kv_admin` (var.kv_admin_principal_ids):**

```sh
terraform state mv \
  'azurerm_role_assignment.kv_admin' \
  'module.kv_admin["<oid>"].azurerm_role_assignment.this'
```

**`module.kv_secrets_reader` (var.kv_secrets_readers):**

```sh
terraform state mv \
  'azurerm_role_assignment.kv_secrets_reader' \
  'module.kv_secrets_reader["<oid>"].azurerm_role_assignment.this'
```

Run one command per OID. If the bare address does not exist in your state (e.g. you deployed first on v0.2.26+), no action is needed.

## Breaking changes (v0.2.91)

### `principal_type` corrected on `module.kv_admin` and `module.kv_secrets_reader`

Both grants previously inherited the `RoleAssignment` module default `principal_type = "ServicePrincipal"`, which was wrong for these principals:

- `var.kv_admin_principal_ids` holds **mixed** users/groups/SPNs → now passes `principal_type = null` (Azure auto-detect).
- `var.kv_secrets_readers` holds **Entra ID group** OIDs → now passes `principal_type = "Group"`.

`principal_type` is `ForceNew` on `azurerm_role_assignment`. The next `terragrunt apply` will **recreate** these role assignments (destroy + create) once. The grants are functionally identical before and after — only the principal-type metadata changes — but expect the resources to show as replaced in the plan.

> Note: with `principal_type = null` on `module.kv_admin`, Azure re-introduces the AAD lookup race on first apply for freshly-created principals. A re-run resolves it. The explicit `"Group"` on `module.kv_secrets_reader` avoids this.

## Composed modules

| Module | Path | Purpose |
|--------|------|---------|
| KeyVault | `../KeyVault` | Cluster Key Vault for DES CMK + secrets |
| Naming | `../Naming` | ILB name (slug `lbi-`) |
| ResourceLock | `../ResourceLock` | Optional management lock on the ILB |
| RoleAssignment | `../RoleAssignment` | KV RBAC (Admin, Crypto, Secrets User) |

### Migration recipe for callers upgrading from v0.2.24 or earlier

If your previous deployment had this module create the RG (the default behavior in v0.2.24 and earlier), follow this 4-step recipe to avoid destroying the existing RG and the resources beneath it (KV + DES + UAI + VMs + NICs + ILB — all the Palo cluster infrastructure):

1. **Move RG ownership to your root config.** Add a `module "palo_rg" { source = "../ResourceGroup" ... }` (or equivalent) to your root. Pass it the SAME name the module previously generated (i.e. `rg-{subscription_acronym}-{environment}-{region_code}-{workload}`).

2. **Add a `removed` block in your root config** to release the RG from PaloCluster state without destroying it Azure-side:

   ```hcl
   removed {
     from = module.palo_cluster.azurerm_resource_group.this
     lifecycle {
       destroy = false
     }
   }
   ```

3. **Run `terraform state mv`** to move the RG into the new owner's state path:

   ```bash
   terraform state mv \
     module.palo_cluster.azurerm_resource_group.this \
     module.palo_rg.azurerm_resource_group.this
   ```

4. **Pass the new RG to PaloCluster**:

   ```hcl
   module "palo_cluster" {
     source              = "..."
     resource_group_name = module.palo_rg.name
     # other args...
   }
   ```

The KV + DES + VMs + NICs + ILB continue to live under the PaloCluster module's address paths and are NOT affected by the RG ownership transfer (they reference the RG by name, not by Terraform resource address).

### `output "resource"` removed

The v0.2.24 module exposed `output "resource"` as the raw `azurerm_resource_group.this` object. This is removed in v0.2.25 (no longer applicable post-RG-drop). Use `output "resource_group_name"` for the RG name reference.

### `output "resource_group_id"` removed

The v0.2.24 module exposed `output "resource_group_id"`. This is removed in v0.2.25. If you need the RG ID, add a `data "azurerm_resource_group" "this"` lookup in your root config.


## Private-access verification

The mocked `key_vault_network.tftest.hcl` scenarios exercise default, true, null
and false. CI also compares their full managed-resource plans, inspecting the
actual nested KeyVault resource: only `public_network_access_enabled` may differ.
Keys, DES, VMs, UAMI, ACLs, purge protection and RBAC must retain identical planned
configuration. All runs use `command = plan`; no Azure or consumer state is used.

From this module directory after backend-free initialization and validation:

```text
python ../../scripts/test-connectivity-private-access.py --module PaloCluster
```

Verified locally with Terraform 1.12.2 and AzureRM 4.80.0. These tests do not prove
runtime DES/agent connectivity or a no-replacement plan against live resources.

## DES rotation verification

`tests/des_rotation.tftest.hcl` adds plan-only provider-mocked coverage for null
and default inputs, P30D/P90D adoption of a current key without expiration,
before-expiry rotation, disabled encryption, rotation to a later version with
a different expiry, and an initial date that has since passed. It rejects both
or missing triggers, invalid/null durations and dates, insufficient margins,
invalid version metadata, a disabled current version and later versions with
missing/past expiry. The basic and Key Vault network suites remain in place.

Capture `terraform test -json -verbose` to a local log after backend-free init
and validation. From the module directory, use Python 3 to inspect it:

```text
python tests/check_des_rotation_plans.py <mock-test-log.jsonl>
python tests/check_des_provider.py <mock-test-log.jsonl> --terraform <terraform-binary> --provider-version 4.80.0
```

The first check compares every managed resource and existing output. Only the
key's rotation policy and selected expiration may differ across adoption modes.
The second check transfers the actual module's planned key arguments into a
temporary native AzureRM fixture with synthetic local state. Initialization may
download the pinned provider; planning uses fake CLI responses, disables remote
validation/registration, uses `-refresh=false`, and rejects outbound requests
through a local proxy. It never calls the real Azure CLI or touches an existing
state. No apply is performed. It verifies default/repeated no-op plans,
no-expiry adoption as update-only, preservation of a rotated expiry, a control
that demonstrates frozen-date drift, and rejection of expiry removal by
`prevent_destroy`. Artifacts are retained in the printed temporary directory.
AzureRM 4.77.0 is also supported by this offline check's version argument.

The DES delivery was verified with Terraform 1.12.2: its 44 module scenarios (16 retained and 28 new),
complete plan comparisons, and seven native offline checks each on AzureRM
4.77.0 and 4.80.0. The default managed-resource plan and all existing outputs
also match consumed revision `bae50a9f78ce0fb438fa0cec8c7bc7e767a7d06e`.

These layers test configuration and native provider diff behavior separately.
The source review above establishes versionless reads/updates; offline plans
cannot prove service timing or remove the plan/apply race. The consumer must still
produce a fresh real adoption plan from an authorized private agent, with no
business-resource replacement, before activation. Modules executes no Azure
plan or apply for this delivery.

## Changelog — next global release

- Add opt-in IN composition with a caller-owned DES and password vault, SSH-only
  authentication, optional ILB and explicit four-resource address migration.
  Expose safe NIC metadata maps and an optional public Standard facade with
  a three-zone static IP, untrust-only backend pool and explicit TCP/UDP rules.
  Preserve the default composition settings and internal DES rotation; no implicit grants,
  service mappings, outbound SNAT rules or appliance changes.
- Enforce the existing false value of `allow_extension_operations` by removing
  only that VM lifecycle exception. Retain image-upgrade tolerance, destroy
  protection and every VM default. Document prior removal of generic extensions
  and in-place consumer adoption without a VM replacement or reboot.
- Add opt-in DES key rotation policy and existing-version expiration adoption,
  preserving historical defaults and all resource addresses. Read current-version
  metadata to retain expiry after rotation; reject conflicting triggers, invalid
  schedules and unsafe or missing expiration metadata. Document provider timing
  limits, conditional DES safety and retention of old versions.
- Add opt-in private access for the existing disk-encryption vault through
  `kv_public_network_access_enabled`, retaining true by default and preserving
  the trusted-service bypass, ACLs, RBAC and all encryption/VM resources.
