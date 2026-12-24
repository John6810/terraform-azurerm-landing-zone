---
name: module-review-rubric
description: Shared review criteria for this repository's Terraform module schema, Azure architecture, security, compatibility, tests and documentation. Use during a module review or remediation.
---

# Module review rubric

Apply the checks relevant to the module's actual responsibility. This rubric does not require every module to expose the same variables or deploy the same supporting resources.

Read [architecture guidance](../../../docs/azure-module-architecture.md) for ownership and workload tradeoffs. Use [agent workflows](../../../docs/agent-workflows.md) for tools, check selection and review persistence.

## 1. Schema and platform evidence

- Check arguments, nested blocks, required fields and deprecations against the resolved provider version. Record that version; a constraint such as `~> 4.0` is not an exact pin.
- Check AzAPI bodies against the exact ARM API version. Check AzureAD/Kubernetes and other providers against their own schemas.
- Verify Azure behavior, defaults, limits and GA/preview claims with official documentation. If verification is unavailable, identify the gap instead of inventing a defect.
- An available newer dependency alone is not a finding. Explain a concrete incompatibility, security problem, deprecation or supported-version requirement.

## 2. Security and resource ownership

- Assess public access, private connectivity, DNS, ingress/egress and firewall defaults as a complete access path.
- Check least-privilege RBAC, data-plane vs control-plane access, secret handling and rotation ownership.
- Preserve sensitive values. Prefer explicit nonsecret resource keys instead of removing sensitivity from entire maps.
- Identify ownership of resource groups, keys, DNS groups, diagnostics and role assignments. Do not duplicate caller-owned resources.
- Review locks and lifecycle ignores in context, including Azure Policy/controller ownership. A secure-by-default recommendation may have compatibility and cost effects that must be disclosed.

## 3. Module contract and architecture

- Follow the existing module's file organization and provider requirements. Do not flag a justified topic split or non-Azure helper for failing a universal four-file/variable template.
- Reuse sibling modules with relative sources where their contracts fit. Check `Naming` before introducing naming logic, while respecting explicit-name and non-resource modules.
- Evaluate AVM/custom choices by capability, lifecycle, policy and migration impact, not by branding alone.
- Inspect caller-known collection keys, optional/null behavior, output sensitivity and plan-time unknown values.
- Flag accidental changes to names, state addresses, defaults, provider aliases or resource ownership and show the affected consumer behavior.

## 4. Tests and documentation

- Use current CI/module checkers; inspect tests before execution to ensure isolation from real Azure.
- Prefer behavioral tests of validators, ownership, composition and upgrade compatibility to snapshots of implementation text.
- Include negative inputs and legitimate unknown values when they expose a real regression risk.
- Keep README/CONTRACT inputs, outputs, examples, prerequisites and migration notes consistent with code.
- Report unavailable/missing tests explicitly. Mocked tests do not prove data-plane reachability, quota availability or recovery.

Use the maintained [test decisions](../../../docs/agent-knowledge/terraform-tests.md) for mock timing and null/failure semantics, and [state-migration decisions](../../../docs/agent-knowledge/state-migrations.md) when addresses or ownership change.

## 5. Cross-module and operational effects

- Inspect relative-source consumers of changed primitives; protect composition contracts.
- Check for conflicting ownership, unexpected privileges, dependency cycles and broad lifecycle suppression.
- Consider monitoring, backup/restore, capacity and recurring cost in proportion to the module's responsibility.
- Do not assume a fixed subscription, region, topology, RTO/RPO or premium SKU without an actual requirement.

## Findings

Use `CRITICAL`, `IMPORTANT` or `MINOR` for new findings. Use `COMPLIANT` only as a reviewed-scope verdict. Preserve legacy severity labels in existing reports and explain any mapping.

Each finding needs: stable ID, severity, module, file/line, reproducible trigger or concrete evidence, impact and recommended fix. Separate confirmed defects from proposals and unverified concerns. Include revision, provider/tool versions and a passed/failed/not-run validation summary.
