# Modules repository instructions

## Repository and authority

This is the Azure Terraform module library consumed by downstream Terragrunt repositories. Modules live under `modules/<Name>/`; there is no deployable Terraform root module in this checkout. Discover the current catalogue instead of relying on an old module count.

Check `git remote -v` before remote work. Derive the Azure DevOps organization, project and repository from the configured origin. `pipelines/publish-github.yml` describes one-way snapshot publication to GitHub; do not treat the mirror as the contribution target without an explicit change of workflow.

Use current code, module contracts, tests and official version-specific documentation as evidence. The maintained references in `docs/agent-knowledge/` cover testing, composition and state migrations with dated evidence. They do not replace version-specific schemas or prove that a finding remains open. Consult retired notes in Git only for a historical investigation.

Respond in the user's language. Keep code identifiers, repository documentation and review records in English unless requested otherwise.

## Scope and infrastructure boundaries

- This repository builds and validates reusable modules. Do not deploy or destroy infrastructure from it, including through Terraform, Terragrunt, Azure tools, scripts or an unmocked test. Prepare downstream adoption instructions when deployment is needed.
- Do not read state, real environment variable files, credentials, secret values or consumer tfvars for ordinary module work. The tracked synthetic `tflint.tfvars` fixture is an exception when running the documented lint check. Inspect filename and purpose before opening any other fixture.
- Keep documentation, examples and fixtures environment-neutral: use reserved example domains, synthetic IDs and fictional resource names and address plans. Keep real deployment inventories and operational reports in the consumer repository. Preserve public Azure service endpoints and built-in role/policy IDs. Changing a legacy active default requires a separate compatibility decision.
- Local edits and checks within the requested scope may proceed. Respect existing user authorization; do not repeatedly ask to perform an already requested fix. Commit, push, publish, merge, tag, rerun a remote pipeline or change Azure/ADO state only when the task authorizes that action.
- Agent instructions and the repository's command-prefix rules are not a separate security sandbox. Agents inherit the parent session's permissions. Never claim read-only enforcement just because a role says "read-only".
- Preserve unrelated edits and staging. Before writing, inspect status and the relevant diff. When delegating, give each writer explicit file ownership and tell it that other agents may be editing the same checkout.

## Module design

- Read the module's `README.md`, `CONTRACT.md` when present, `version.tf`, inputs, outputs, tests, and affected callers before changing an interface.
- Preserve state addresses, caller-owned resources, resource names and plan-known collection keys. Treat changes to defaults, identity, networking, provider versions and replacement behavior as consumer-visible changes.
- Cross-module sources inside this repository use relative paths. Reuse `Naming`, `ResourceLock`, `RoleAssignment` and other primitives where their actual contracts fit. Do not impose resource-group, naming, tag or lock inputs on subscription-scoped or non-resource helpers.
- Terraform requirements and provider constraints come from the target module and CI, not memory. `~> 4.0` is a compatible-version range, not an exact AzureRM pin. Record the resolved version when checking schemas.
- Prefer existing primitives or an appropriate versioned AVM module for new work, but compare interface, lifecycle, policy and migration implications before replacing a custom implementation.
- For architecture decisions, read [the Azure module architecture guide](docs/azure-module-architecture.md). Recommendations there guide new decisions; they do not authorize a repo-wide refactor.

## Evidence and tools

Read [agent workflows](docs/agent-workflows.md) for the available-tool strategy and role boundaries.

- Discover the tools actually exposed in the session. Current integrations use Azure MCP and Azure DevOps MCP; do not invent legacy tool names or require a missing connector.
- Verify changed Terraform arguments against the exact resolved provider schema or official versioned documentation. AzureRM, AzAPI, AzureAD and Kubernetes require different sources; AzureRM schema alone does not validate an ARM request body.
- For Azure capabilities, regions, quotas, limits and service lifecycle, use official Microsoft documentation. Live checks require an explicit target subscription/region; the CLI default is not proof of scope.
- Distinguish source inspection, successful local validation, live Azure observations and proven deployment behavior. Missing tools or credentials mean an unperformed check, never a pass.

## Validation

Run commands in the target module, not the repository root. Follow the relevant branch of `pipelines/ci-modules.yml` and any module-specific checker.

Typical validation is `terraform fmt -check`, `terraform init -backend=false -input=false`, `terraform validate`, then the applicable offline test. Initialization downloads dependencies and writes a local cache/lockfile; it is not read-only. For a strict no-write review, use an isolated scratch copy or report the check as unperformed.

Before `terraform test`, inspect tests, helper scripts and provider aliases to confirm they do not reach real Azure. A test may contain an apply phase: use it only when all infrastructure providers involved are mocked or safely overridden. Never assume "test" means no deployment. Do not run `init -upgrade` during an unrelated fix.

When a primitive changes, inspect its relative-source consumers and run relevant composition checks. Report checks as passed, failed or not run, with the reason. Do not silently skip missing linters or treat mocked tests as Azure readiness proof.

## Workflows and delegation

Project roles are in `.codex/agents/*.toml`; skills are in `.agents/skills/*/SKILL.md`. Roles inherit the session model, including Astra when selected; no agent pins a different model.

| Request | Role / skill |
| --- | --- |
| Review one module | `module-reviewer` / `review-module` |
| Fix selected findings | `module-fixer` / `fix-module` |
| Assess module/stack architecture | `azure-module-architect` / `azure-module-architecture` |
| Check live target prerequisites | `azure-readiness-validator` |
| Diagnose failing Azure DevOps CI | `azure-pipeline-doctor` |
| Prepare or manage an authorized ADO PR | `ado-pr-agent` |
| Prepare the next release | `release-orchestrator` |

The review and architecture skills request a focused subagent when available; execute their workflow directly if custom roles are not loaded or delegation is unavailable. Do not spawn all roles by default. Keep dependent edits sequential and give each delegated task a bounded scope.

Reviews use [the shared rubric](.agents/skills/module-review-rubric/SKILL.md). The reviewer returns findings; the caller maintains `REVIEW/`. Preserve existing findings and explicitly track resolution rather than replacing history.

## Releases

One global `vX.Y.Z` tag releases the module family. Existing legacy per-module tags remain historical references. Follow the README's pre-1.0 breaking-change convention, and disclose consumer migration steps for every breaking change. Prepare notes first; do not create tags, push all tags or publish a release as an incidental part of module work.
