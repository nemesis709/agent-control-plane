# Agent instructions

## Product mission

Stop operating agents. Start directing work.

Build a human–agent work interface, not an agent runtime, IDE or general-purpose project manager. README.md defines product scope; README.ko.md is its Korean companion.

## Mandatory scope gate

Before proposing or implementing a feature:
1. Check whether Paseo or Orca already provides it. Reuse it via a thin adapter or link.
2. Explain how it reduces human effort or decision latency.
3. Check whether it remains useful when the execution provider changes.
4. Reject or defer features that do not serve human intent, context, delegation or decisions.

Do not implement a parallel runtime, session/worktree manager, terminal, editor, diff viewer, model manager or remote relay. Do not expand scope without explicit human approval.

## Priorities

- P0: hardware/RGB feasibility, voice, pointer context, Paseo delegation.
- P1: decision inbox and A2UI feasibility.
- P2: generic MCP intake and connector configuration GUI after core validation.
- Deferred: mobile apps, remote infrastructure and marketplace.

## Architecture

Keep OS-specific adapters thin. Define extension contracts only as required by validated use cases. Keep runtime state in the runtime; retain task-level references locally. Treat A2UI as an optional presentation protocol, not an authorization mechanism. Verify external API capabilities before relying on them.

## Change workflow

Use OpenSpec for material changes. Obtain human approval for scope or design changes before implementation. Define acceptance criteria and run relevant tests; report evidence and limitations. Never claim an unverified integration works. Do not grant agents authority to approve their own actions.

Keep secrets, real work context, screenshots and transcripts out of Git. Use least privilege and explicit capture. Require separate authorization for destructive operations, deployments, payments and sensitive data access.

Prefer small, reversible changes. Measure human time, interventions, decision latency and safe delegation rather than feature count.
