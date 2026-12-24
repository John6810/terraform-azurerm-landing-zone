---
name: fix-module
description: Resolve selected Terraform module review findings with scoped code, test and documentation changes, then validate the result. Use when asked to remediate existing findings.
---

# Fix module findings

Resolve the target module and selected findings from the user's request and the latest relevant record in `REVIEW/`. Read [AGENTS.md](../../../AGENTS.md), [the rubric](../module-review-rubric/SKILL.md) and [agent workflows](../../../docs/agent-workflows.md).

"Fix all findings in this review" is sufficient selection. Ask only if the review/selection is ambiguous or a material design choice remains unresolved; do not ask again for an already authorized fix.

1. Read status, the existing diff, current code/tests and the relevant [maintained reference](../../../docs/agent-knowledge/README.md). Confirm that the findings still apply.
2. Establish a small change scope. Include a sibling consumer only when needed to keep the requested contract correct, and explain the dependency. Do not recreate a removed module because an old memory mentions it.
3. Use `module-fixer` for a delegated implementation when requested and available; give it exclusive file ownership and disclose that others may be editing. Otherwise perform the workflow directly.
4. Verify changed schema/API assumptions, apply the minimal coherent fix, and add or update meaningful regression checks and documentation where behavior changes.
5. Run the module's relevant CI checks and affected composition checks, with tests isolated from real Azure. Mark unavailable checks explicitly.
6. Report the diff, finding-by-finding outcome and any compatibility/migration effects. Update the relevant review status only for findings actually resolved by evidence; do not overwrite historical reports.

Do not commit, push, tag or deploy as an incidental part of remediation. If the user's broader request authorizes delivery, the caller handles that separately after validation.
