---
name: azure-module-architecture
description: Assess or design the architecture of this repository's Azure Terraform modules and stacks, including resource ownership, AVM choices, private access and consumer migration. Use for architecture decisions rather than implementation.
---

# Architect an Azure module or stack

Read [AGENTS.md](../../../AGENTS.md) and [the architecture guide](../../../docs/azure-module-architecture.md). Use [agent workflows](../../../docs/agent-workflows.md) to discover available tools. For interface or ownership changes, consult the relevant [composition or migration reference](../../../docs/agent-knowledge/README.md).

1. Resolve the affected module/stack and read its current contract, implementation, tests and direct consumers. Identify the actual design question before proposing changes.
2. Establish resource/state ownership, interfaces, network/identity/policy dependencies and lifecycle. Separate observed repository behavior from target assumptions.
3. Use `azure-module-architect` for a bounded design assessment when available; otherwise perform the workflow directly. Request a report, not IaC changes.
4. Verify decisive Azure claims with official sources. A live readiness check needs the named subscription and region; do not infer them. Work on the repository-level decision while missing target details are clarified.
5. Compare realistic options only where a tradeoff exists. Include security, reliability, operations, performance and cost implications proportionally.
6. Recommend the smallest coherent design, with evidence, compatibility risks, ownership boundaries and acceptance checks. Include a dependency diagram when useful.
7. Return the decision in chat unless a document is requested. A requested ADR/design note is a proposal until approved; record assumptions and unresolved decisions.

Do not deploy resources or change Terraform/pipelines in this role. If implementation is also requested, provide the scoped design first and let the caller perform the authorized implementation with a suitable role.
