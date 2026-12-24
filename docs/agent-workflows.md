# Codex workflows for Modules

This repository provides seven project agents and four skills. Agents inherit the model and reasoning effort selected in the parent session; the migration does not change the user's global configuration or install MCP servers.

## Start using the configuration

Open a new Codex chat in this repository after the migration so project instructions and custom agents are discovered. If the existing chat does not list a role, do not claim it is loaded: use the role instructions directly or reopen the repository in a new chat. Project configuration and rules require a trusted project.

Examples:

- `$review-module KeyVault`
- `$fix-module KeyVault findings F-2 and F-4 from its latest review`
- `$azure-module-architecture WafStack: assess ownership and upgrade compatibility`
- "Use azure-pipeline-doctor to diagnose build 123 in Modules."
- "Use release-orchestrator to prepare notes from the latest reachable release tag."

Skill availability and selection depend on the Codex client. Natural-language requests work with the same workflows; the old slash commands and argument substitution are not used.

## Tools and source selection

Discover concrete schemas before making calls. Tool names below describe the migration session, not an API guaranteed to stay fixed.

| Need | Available route | If unavailable |
| --- | --- | --- |
| Microsoft/Azure documentation | Azure `documentation` router: discover with `learn=true`, then search and fetch | Official Microsoft Learn pages |
| Azure target inventory/readiness | Relevant Azure MCP router and documented read operations | Explicitly scoped read-only CLI/API if already available; otherwise report unverified |
| ADO repository/PR data | Azure DevOps `repo_repository` and current PR tools | Existing authenticated ADO CLI/API, scoped to the verified remote |
| ADO build diagnostics | Azure DevOps `pipelines_build`, `pipelines_build_log`, `pipelines_run` | Available read-only build/log API |
| Terraform provider arguments | `terraform providers schema -json` after backend-disabled initialization; official docs for the resolved version | Terraform MCP if one is actually available; otherwise mark missing evidence |
| AzAPI request/response shape | ARM/Bicep template reference for the exact resource type and API version; AzAPI provider documentation | Do not infer ARM body fields from AzureRM |
| Local checks | Terraform and installed linters; CI's module-specific scripts | Name the missing check and its impact |

For router tools, inspect supported subcommands and required fields. A read-only role must choose read operations even when a connector also exposes writes. Do not hardcode fictitious tool calls from old notes.

Backend-disabled initialization is suitable for library checks but still writes files/downloads code. Record resolved provider/module versions; the repository ignores provider lockfiles. Avoid upgrade resolution unless upgrading dependencies is part of the task.

## Role contracts

| Role | Output and allowed local writes | External actions |
| --- | --- | --- |
| module-reviewer | Returns evidence-backed findings; no code, review-file or memory writes | Read-only |
| module-fixer | Scoped source/tests/docs changes; reports diff and checks | No deployment; delivery only through explicitly authorized workflow |
| azure-module-architect | Architecture assessment or requested decision document; no IaC changes | Read-only |
| azure-readiness-validator | Dated prerequisite report for a named subscription/region | Read-only |
| azure-pipeline-doctor | Build/log diagnosis and proposed fix; no source changes | No queue, rerun, cancellation or pipeline update |
| ado-pr-agent | Prepares exact PR/work-item payload from existing changes | Executes only the actions authorized by the user; no incidental vote/merge |
| release-orchestrator | Draft notes and version proposal under `RELEASE/` when requested | No commit, tag, push or publishing by this role |

The caller owns review persistence and any new knowledge entries. Preserve reviewers' independence: do not ask a fixer to silently rewrite a review into a passing verdict.

## Validation selection

Read the current pipeline rather than copying its command list indefinitely. At migration, CI uses Terraform 1.12.2 and selects:

- PrivateEndpoint, PaloCluster, StorageAccountStack, DnsResolver: `scripts/test-connectivity-private-access.py`.
- ApplicationGatewayManaged, WafStack: `scripts/test-waf-modules.py`, plus the composition/native checks wired by the pipeline.
- PrivateDnsZones and SubscriptionFeatures: the module's `tests/check_contract.py`.
- Other modules with tests: the applicable `terraform test` suite, after verifying isolation from real providers.
- FinOpsHub: also `scripts/test-finops-contracts.py`.

Inspect each script's arguments and working directory. For shell paths on Windows, use the native shell safely; do not translate Unix deletion commands through nested shells.

Use the security pipeline's actual configuration for TFLint, Checkov and Trivy. Do not regenerate the accepted Checkov baseline to hide a regression.

## Review records

Use stable finding IDs, a severity, module/file/line, evidence, impact, proposed fix and status. Keep the existing A1-A5 grouping:

| Domain | Typical coverage | File when needed |
| --- | --- | --- |
| A1 | Compute, AKS, AVD, VM and container runtime | `REVIEW/A1-compute.md` |
| A2 | VNet, subnet, NSG, routing, IPAM, regional network composition | `REVIEW/A2-network.md` |
| A3 | WAF/gateway, DNS, private connectivity, WAN and network inspection | `REVIEW/A3-edge-dns.md` |
| A4 | Data services, storage, registries, keys, secrets and encryption | `REVIEW/A4-data-storage-crypto.md` |
| A5 | ALZ, policy, identity, management, monitoring, security and FinOps | `REVIEW/A5-alz-gov-monitoring.md` |

Prefer the module's existing location in `REVIEW/INDEX.md` when present; do not relocate old reviews just to match this table. For a new module, choose its primary responsibility and record the rationale if ambiguous. Create a missing domain file when filing its first review. Update the index without discarding prior entries.

Old records mix IMPORTANT/MINOR and MEDIUM/LOW/NIT. Preserve their original text and IDs; state any severity mapping used for a new review. COMPLIANT is a verdict, not a finding severity.

## Command rules and their limits

`.codex/rules/modules.rules` rejects direct Terraform/Terragrunt apply/destroy command prefixes in supported Codex policy evaluation. It does not recreate the former assistant's file-read denials, protect credentials or establish a sandbox.

Prefix rules do not exhaustively cover absolute executable paths, aliases, arguments preceding the subcommand, every shell wrapper or MCP operations. Current session permissions still govern execution. Never work around a rule by using another spelling, wrapper or tool. Infrastructure deployment remains outside this repository's workflow regardless of syntax.

Validate the rules without executing the proposed command:

~~~text
codex execpolicy check --rules .codex/rules/modules.rules -- terraform apply
codex execpolicy check --rules .codex/rules/modules.rules -- terraform validate
~~~

The first should return forbidden; the second should have no matching repository deny rule. Do not interpret the latter as proof that every parent policy permits it.

## Migration and maintenance

Seven TOML roles and four skills provide the repository workflows. [Maintained engineering references](agent-knowledge/README.md) replace the old memory archive with testing, composition and state-migration guidance. Module-specific knowledge belongs in the module's README/CONTRACT and tests. Retired notes remain available in Git; do not recreate release diaries or copied schema catalogues as active instructions.

Maintain one source of truth for project constraints in `AGENTS.md`. Keep long technical knowledge in focused references. Validate skill frontmatter and TOML after changes; check links and realistic cases such as a missing tool, incomplete readiness evidence and a module with no previous review.

Official configuration references, checked 2026-11-05: [AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md), [skills](https://learn.chatgpt.com/docs/build-skills), [custom agents](https://learn.chatgpt.com/docs/agent-configuration/subagents), [command rules](https://learn.chatgpt.com/docs/agent-configuration/rules).
