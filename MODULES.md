# Terraform module catalogue

Browse the 105 module directories below. The [quickstart](README.md) shows how to consume a module from GitHub. Examples use the public main branch. Pin a public commit SHA for repeatable builds.

### Networking

| Submodule | Description |
|-----------|-------------|
| [Vnet](./modules/Vnet/) | Virtual Network with optional inline subnets, DDoS, and lock |
| [NetworkStack](./modules/NetworkStack/) | Regional spoke/hub bundle: RG + Network Watcher + VNet + subnets/NSGs/route tables (azapi) |
| [SubnetWithNsg](./modules/SubnetWithNsg/) | Subnet + NSG in a single API call (azapi, for Azure Policy compliance) |
| [NSG](./modules/NSG/) | Multiple Network Security Groups with validated rules |
| [RouteTable](./modules/RouteTable/) | Route Table with validated routes and lock |
| [VNetPeering](./modules/VNetPeering/) | VNet peerings (one direction per entry) |
| [NatGateway](./modules/NatGateway/) | NAT Gateway StandardV2 (zone-redundant, azapi) |
| [DnsResolver](./modules/DnsResolver/) | Private DNS Resolver with inbound/outbound endpoints and forwarding rules |
| [PrivateDnsZones](./modules/PrivateDnsZones/) | All Private Link (`privatelink.*`) DNS zones via AVM pattern module |
| [PrivateDnsZonesCorp](./modules/PrivateDnsZonesCorp/) | Corporate-internal Private DNS zones linked to VNets (companion to PrivateDnsZones) |
| [PrivateEndpoint](./modules/PrivateEndpoint/) | Private Endpoints for PaaS services with DNS zone groups |
| [PrivateEndpointApprovals](./modules/PrivateEndpointApprovals/) | Exact ADF/Grafana connection approvals with explicit selectors |
| [NetworkWatcher](./modules/NetworkWatcher/) | Network Watcher with optional inline Resource Group |
| [FlowLogs](./modules/FlowLogs/) | VNet Flow Logs + optional Traffic Analytics (modern VNet-targeted API) |
| [DdosProtection](./modules/DdosProtection/) | DDoS Protection Plan |
| [ExpressRouteCircuit](./modules/ExpressRouteCircuit/) | ExpressRoute Circuit with optional Private + Microsoft peering |

### Compute & Containers

| Submodule | Description |
|-----------|-------------|
| [Aks](./modules/Aks/) | Private AKS cluster (CNI Overlay, KMS v2, OIDC/WI, Defender, Prometheus) |
| [AksStack](./modules/AksStack/) | RG + AKS + supporting resources composed in a single deploy |
| [KubernetesClusterExtension](./modules/KubernetesClusterExtension/) | ARM-managed AKS cluster extension (Microsoft.KubernetesConfiguration) |
| [ArgoCDBootstrap](./modules/ArgoCDBootstrap/) | Argo CD repo connection + root Application CRD (assumes Argo CD already installed) |
| [ContainerRegistry](./modules/ContainerRegistry/) | ACR Premium with zone redundancy, RBAC, and lock |
| [ApplicationGateway](./modules/ApplicationGateway/) | Application Gateway WAF v2 with DRS 2.1 managed rules |
| [ApiManagement](./modules/ApiManagement/) | Native Azure API Management service with Naming, SKU, networking and optional identity |
| [ApiManagementMcpPassthrough](./modules/ApiManagementMcpPassthrough/) | Entra-protected Streamable HTTP MCP publication on an existing API Management gateway |
| [ApiManagementRestMcp](./modules/ApiManagementRestMcp/) | Explicit REST operation allowlist published as native MCP tools, with delegated authorization on both APIs |
| [FoundryProjectCapabilityHost](./modules/FoundryProjectCapabilityHost/) | Basic Agents capability host under an existing Foundry project, with explicit ownership and destruction protection |
| [Vm-Windows](./modules/Vm-Windows/) | Windows VM (NIC, Entra login, MSI, optional CMK disks + data disks) |
| [ComputeGallery](./modules/ComputeGallery/) | Compute Gallery (Shared Image Gallery) + optional Trusted-Launch image definition |

### Azure Virtual Desktop (AVD)

| Submodule | Description |
|-----------|-------------|
| [AvdHostPool](./modules/AvdHostPool/) | AVD Host Pool (Pooled/Personal) with auto-rotating registration token |
| [AvdSessionHost](./modules/AvdSessionHost/) | Windows session-host VMs (Entra Join → AVD DSC → FSLogix) |
| [AvdApplicationGroup](./modules/AvdApplicationGroup/) | AVD Application Group (Desktop or RemoteApp) bound to a host pool |
| [AvdWorkspace](./modules/AvdWorkspace/) | AVD Workspace aggregating application groups for the client |
| [AvdScalingPlan](./modules/AvdScalingPlan/) | AVD Autoscale plan (schedule-based start/stop/drain) |
| [AvdImageTemplate](./modules/AvdImageTemplate/) | Azure Image Builder template (azapi): marketplace base → scripts → Compute Gallery version |
| [AvdStack](./modules/AvdStack/) | Composite: HostPool + Application Groups + Workspace (+ Scaling Plan, + Session Hosts) wired end-to-end |

### Security & Identity

| Submodule | Description |
|-----------|-------------|
| [KeyVault](./modules/KeyVault/) | Key Vault with RBAC, network ACLs, lock, and role assignments |
| [KeyVault-Key](./modules/KeyVault-Key/) | Key Vault keys (RSA/EC) with rotation policies |
| [ManagedHsmKeys](./modules/ManagedHsmKeys/) | RSA-HSM keys on an existing activated Managed HSM, with explicit expiry and adoption guidance |
| [KeyVault-Secrets](./modules/KeyVault-Secrets/) | Push secrets (caller-provided or auto-generated) to an existing Key Vault |
| [KeyVaultStack](./modules/KeyVaultStack/) | RG + Key Vault + Private Endpoint (single deploy) |
| [TlsSelfSignedCert](./modules/TlsSelfSignedCert/) | Self-signed TLS cert imported into a Key Vault (internal/non-prod) |
| [ManagedIdentity](./modules/ManagedIdentity/) | User-Assigned Managed Identity with federated credentials and RBAC |
| [RbacAssignments](./modules/RbacAssignments/) | Bulk RBAC assignments for Entra ID groups and managed identities |
| [RoleAssignment](./modules/RoleAssignment/) | Thin single-grant `azurerm_role_assignment` wrapper (cross-scope, no azuread dep) |

### Network Security (NVA)

| Submodule | Description |
|-----------|-------------|
| [PaloCluster](./modules/PaloCluster/) | Palo Alto VM-Series HA cluster (ILB, CMK encryption, App Insights) |
| [vwan](./modules/vwan/) | Virtual WAN + Hubs + VPN Sites + S2S connections |

### Monitoring & Observability

| Submodule | Description |
|-----------|-------------|
| [AzureMonitorWorkspace](./modules/AzureMonitorWorkspace/) | Azure Monitor Workspace (Managed Prometheus) with optional PE |
| [PrometheusCollector](./modules/PrometheusCollector/) | DCR + recording rules for AKS Prometheus metrics |
| [PrometheusAlertRules](./modules/PrometheusAlertRules/) | AMBA-style Managed Prometheus alert rule groups for AKS |
| [ContainerInsightsCollector](./modules/ContainerInsightsCollector/) | Explicit DCR/DCRA for Container Insights → LAW (oms_agent override) |
| [LogAnalyticsAlerts](./modules/LogAnalyticsAlerts/) | KQL scheduled-query alerts + optional Logs Ingestion API pipeline |
| [Grafana](./modules/Grafana/) | Azure Managed Grafana with identity, AMW integration, and Entra RBAC |
| [GrafanaDashboards](./modules/GrafanaDashboards/) | Dashboards and optional folder ownership with a caller-configured Grafana provider |
| [ActionGroup](./modules/ActionGroup/) | Monitor Action Group (email + push receivers) |
| [DiagnosticSettings](./modules/DiagnosticSettings/) | Diagnostic Settings to LAW, Storage, Event Hub, or partner |
| [EntraDiagnosticSettings](./modules/EntraDiagnosticSettings/) | Tenant Entra diagnostic categories and existing LAW, Storage or Event Hub destinations |
| [Ampls](./modules/Ampls/) | Azure Monitor Private Link Scope with scoped services and PE |
| [SecurityCenterWorkspace](./modules/SecurityCenterWorkspace/) | Redirect Defender for Cloud telemetry to a central LAW |
| [FinOpsHub](./modules/FinOpsHub/) | FinOps Hub (Cost Management with ADX + ADF) |

### Governance & Policy

| Submodule | Description |
|-----------|-------------|
| [AlzArchitecture](./modules/AlzArchitecture/) | ALZ Management Group hierarchy, policies, and Defender |
| [AlzManagement](./modules/AlzManagement/) | ALZ Management resources (LAW, Automation Account) |
| [PolicyDefinition](./modules/PolicyDefinition/) | Custom Policy Definitions (sub- or MG-scoped), upstream anchor of the Policy* family |
| [PolicySetDefinition](./modules/PolicySetDefinition/) | Policy Set Definitions (initiatives) — sub- or MG-scoped |
| [PolicyAssignment](./modules/PolicyAssignment/) | Policy assignments (MG/Sub/RG) with optional MSI + inline DINE/Modify role grants |
| [PolicyExemption](./modules/PolicyExemption/) | Policy exemptions (MG/Sub/RG) — canonical 3-scope dispatch pattern |
| [PolicyRemediation](./modules/PolicyRemediation/) | Policy remediation tasks (MG/Sub/RG/Resource) for DINE/Modify effects |

### Platform / Foundation

| Submodule | Description |
|-----------|-------------|
| [Naming](./modules/Naming/) | Resource naming convention using `Azure/avm-utl-naming/azure` |
| [ResourceGroup](./modules/ResourceGroup/) | Resource Groups (map-shape, 1..N per apply) with optional lock + role assignments |
| [ResourceLock](./modules/ResourceLock/) | Management locks (CanNotDelete / ReadOnly) on any scope |
| [StorageAccount](./modules/StorageAccount/) | Storage Account with containers, RBAC, and lock |
| [StorageAccountStack](./modules/StorageAccountStack/) | Storage Account and optional Private Endpoints, including staged backend networking |

Management consumers replacing Terragrunt-generated resource logic should use
the [adoption guide](./docs/management-module-adoption.md) for input contracts,
resource addresses, state transfers and compatibility validation.

### Other modules

- [ActivityLogAlerts](./modules/ActivityLogAlerts/)
- [AlertProcessingRule](./modules/AlertProcessingRule/)
- [ApplicationGatewayManaged](./modules/ApplicationGatewayManaged/)
- [ApplicationInsights](./modules/ApplicationInsights/)
- [AvdInsightsCollector](./modules/AvdInsightsCollector/)
- [CognitiveAccount](./modules/CognitiveAccount/)
- [ConsumptionBudget](./modules/ConsumptionBudget/)
- [ContainerApp](./modules/ContainerApp/)
- [ContainerAppEnvironment](./modules/ContainerAppEnvironment/)
- [DevCenter](./modules/DevCenter/)
- [DevCenterProject](./modules/DevCenterProject/)
- [DiskEncryptionSet](./modules/DiskEncryptionSet/)
- [DomainServices](./modules/DomainServices/)
- [EventGridSystemTopic](./modules/EventGridSystemTopic/)
- [Ipam](./modules/Ipam/)
- [LogAnalyticsWorkspace](./modules/LogAnalyticsWorkspace/)
- [LogAnalyticsWorkspaceTable](./modules/LogAnalyticsWorkspaceTable/)
- [ManagedDevOpsPool](./modules/ManagedDevOpsPool/)
- [ManagedHsm](./modules/ManagedHsm/)
- [ManagedHsmRoleAssignments](./modules/ManagedHsmRoleAssignments/)
- [ManagedHsmStack](./modules/ManagedHsmStack/)
- [OtelIngestion](./modules/OtelIngestion/)
- [PaloInStack](./modules/PaloInStack/)
- [PostgreSqlFlexible](./modules/PostgreSqlFlexible/)
- [RoleDefinition](./modules/RoleDefinition/)
- [SecurityCenterPricing](./modules/SecurityCenterPricing/)
- [SecurityCenterSubscription](./modules/SecurityCenterSubscription/)
- [SecuritySentinel](./modules/SecuritySentinel/)
- [ServiceBus](./modules/ServiceBus/)
- [SqlDatabase](./modules/SqlDatabase/)
- [SqlManagedInstance](./modules/SqlManagedInstance/)
- [SubscriptionFeatures](./modules/SubscriptionFeatures/)
- [Vm-Custom](./modules/Vm-Custom/)
- [WafStack](./modules/WafStack/)
