# Azure module architecture guidance

Repository guidance established on 2026-11-05 from the current module contracts and official Microsoft references. This is a design baseline for future work, not a certification of all modules or a live assessment of Azure.

## Start from the actual responsibility

The repository supplies reusable Terraform modules to independently versioned downstream Terragrunt deployments. Treat the public module interface and state addresses as an API. Separate platform-owned foundations from workload-owned resources; do not turn a leaf module into a second landing-zone bootstrap.

For an architectural change, identify:

1. Resource owner and lifecycle: tenant, management group, subscription, regional platform, workload or application.
2. Existing resources accepted by ID versus resources this module creates.
3. Terraform state boundary, stable keys/addresses and provider aliases passed by the caller.
4. Network, identity, policy and operational prerequisites owned elsewhere.
5. Compatibility with the current consumers, including migration and rollback constraints.

The historical Azure Forge context describes an existing platform and workloads. This guide deliberately does not embed personal tenant/subscription IDs, network addresses or old live inventory. Discover the current target before a target-specific assessment; do not infer it from a local Azure CLI default.

## Repository-specific decisions

| Area | Current evidence to inspect | Design consequence |
| --- | --- | --- |
| Naming | `modules/Naming/` and the actual caller | Reuse the naming contract when applicable; preserve explicit names and avoid silent renames of existing resources |
| Shared primitives | `ResourceGroup`, `ResourceLock`, `RoleAssignment`, `ManagedIdentity` | Check ownership and output shape before composition; do not duplicate resources already owned by a caller |
| Policy-sensitive subnet creation | `modules/SubnetWithNsg/` | Preserve documented atomic ARM behavior and policy prerequisites when comparing AzureRM and AzAPI |
| Private access | `PrivateEndpoint`, `PrivateDnsZones*`, `DnsResolver`, `Ampls` | Review DNS, routing, public exposure and policy ownership together |
| Gateway ownership | `ApplicationGateway`, `ApplicationGatewayManaged/CONTRACT.md`, `WafStack/README.md` | Distinguish controller-managed from declaratively managed gateway fields; preserve the documented closed bootstrap and public-IP ownership contracts |
| Subscription feature registration | `SubscriptionFeatures/README.md` | Keep explicit subscription feature ownership outside regional WAF lifecycles; do not add implicit broad registration |
| Identity and encryption | `DomainServices`, `KeyVault*`, `ManagedHsm*`, `DiskEncryptionSet` | Specify versioned vs versionless references, reader identity, rotation ownership and recovery dependencies |
| Monitoring | `DiagnosticSettings`, `LogAnalytics*`, `AzureMonitorWorkspace`, `Prometheus*`, `OtelIngestion` | Avoid overlapping collection and uncontrolled ingestion; define destinations and operating responsibility |

These are navigation points. Read current contracts and tests before assuming a particular behavior.

## Composition, AVM and providers

Prefer composition over duplicating resource implementations when the primitive's interface and lifecycle fit. Before introducing or replacing a dependency, compare:

- Resource and API coverage, exact version, support status and maintenance.
- Security defaults, identity needs, telemetry choices and policy compatibility.
- Input/output stability, provider requirements and existing state addresses.
- Upgrade, import, replacement and downstream migration implications.

AVM is an option with defined contracts, not a reason to replace every custom module. Existing custom implementations may encode policy timing, controller ownership or migration guarantees that an alternative does not preserve. Document those reasons.

Declare only providers actually required by the module. Validate AzureRM arguments against the resolved AzureRM version; validate AzAPI bodies against the exact ARM API version. Do not equate "provider schema valid" with "Azure accepts this configuration".

## Network and security

- Model the whole access path: client or private build agent, DNS resolver, private zone/link, route/NSG/firewall, endpoint and service access policy. A Private Endpoint by itself is not proof that public access is disabled.
- Keep public network access and public listeners explicit. A private-only default must document how deployment and operations reach required data-plane endpoints.
- Identify the owner of DNS zone groups, routes, role assignments and diagnostic settings. If policy or a controller owns a field, document that ownership before introducing/removing `ignore_changes`.
- Prefer managed identity or workload federation where supported. Scope each role to the required resource and operation; distinguish control-plane and data-plane access.
- Preserve sensitive markings. Avoid complete resource-object outputs when they unnecessarily expose secrets; consider existing consumers before changing outputs. Do not apply `nonsensitive()` to an entire payload to make iteration work.
- Describe key/secret/certificate rotation and bootstrap dependencies. Avoid automatic grant of administrator rights merely to make provisioning succeed.
- Review locks and `prevent_destroy` alongside documented recovery/removal procedures. They are lifecycle controls, not backup strategies.

Service-specific support, defaults and limits must be rechecked in official documentation when they affect a decision.

## Terraform interface and migration

Use stable caller-supplied map keys for resource identity. Do not derive `for_each` keys or resource counts from IDs or secrets only known after creation. Test optional/null inputs and valid plan-time unknowns; a validation must reject invalid input without rejecting legitimate compositions.

A change to an output, resource name, collection key, default, API version or provider constraint can affect consumers even when the HCL diff is small. For each such change, explain:

- Old and new behavior, affected callers and possible replacement.
- Whether the change preserves state addresses and existing ownership.
- Declarative migration where supported, and any manual downstream operation that requires its own authorized rollout.
- Test evidence and what remains to prove in the target environment.

Do not remove lifecycle controls or mask drift globally to make a plan appear clean. Do not offer rollback as guaranteed after an irreversible resource replacement or data migration.

## Reliability, operations and cost

Apply the Well-Architected pillars proportionally to the module's responsibility:

| Concern | Useful question |
| --- | --- |
| Reliability | Which failures are covered by zones, replicas or recovery, and what RTO/RPO did the workload actually request? |
| Security | Which trust boundaries and privileges are introduced, and how are credentials and data protected? |
| Cost | What are the region/SKU, capacity, traffic, logs, backup and licensing assumptions? |
| Operations | Who patches, rotates, monitors, upgrades and restores the service? What evidence will show it works? |
| Performance | What load, scaling limits and bottlenecks drive the selected capacity? |

Do not impose multi-region, premium SKUs or maximum redundancy without a workload requirement. Separate estimated rates from actual expenditure. A quota or regional SKU listing is a prerequisite, not a capacity reservation or deployment guarantee. Replication is not automatically a backup, and mock tests do not prove restore capability.

## Architecture review output

For a small decision, provide a concise recommendation, evidence, tradeoff and open inputs. For a structural change, include a proposed decision record with:

- Context and scope, current evidence and target assumptions.
- Options and recommendation, resource/state ownership and dependency flow.
- Security, reliability, operations and cost consequences.
- Compatibility/migration plan and meaningful acceptance checks.

Keep proposals distinct from approved decisions. A diagram should show ownership and the direction of dependencies when that clarifies the change. No fixed topology, subscription, region, budget or availability target is assumed by this repository.

## Sources

Official Microsoft references checked on 2026-11-05:

- [Azure landing zone design areas](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/landing-zone/design-areas): platform organization, identity, networking, governance and automation.
- [Azure Well-Architected pillars](https://learn.microsoft.com/azure/well-architected/pillars): workload tradeoffs across reliability, security, cost, operations and performance.

Local evidence: module source/README/CONTRACT files above, `pipelines/ci-modules.yml`, `pipelines/iac-security.yml`, and the downstream adoption documents already under `docs/`. Consult current official provider and service documentation for each proposed technical change.
