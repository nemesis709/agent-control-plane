# Native control surface

## ADDED Requirements

### Requirement: Responsive and recoverable physical input
The helper SHALL process physical input independently of runtime availability and restore safe behavior on failure.

#### Scenario: Runtime stalls
- WHEN the runtime stops responding
- THEN physical navigation remains responsive and mutation controls indicate unavailable state.

#### Scenario: Device reconnect
- WHEN USB is reattached or the Mac wakes
- THEN the helper reconnects and restores the current layer without replaying previous actions.

### Requirement: Fresh scoped approvals
The bridge SHALL validate host, agent, request identity and freshness before sending a human approval.

#### Scenario: Stale or ambiguous request
- WHEN the visible target differs from the pending request or the connection generation changes
- THEN the command is rejected and a fresh decision is required.

#### Scenario: Uncertain delivery
- WHEN a mutation times out after transmission
- THEN its outcome is marked uncertain and it is not automatically retried.

### Requirement: Acceptance gates
The candidate SHALL preserve existing keymap behavior and pass paired measurement before replacing Hammerspoon.

#### Scenario: Paired soak
- WHEN baseline and candidate run identical workloads for at least 24 hours each
- THEN report RSS median/peak, CPU, p50/p95 input latency, missed/duplicate inputs and restarts.
- AND candidate has zero observed duplicate or unintended approval actions, no unrecovered crashes, no input loss in a controlled 1000-event test, and no regression in p95 latency.
- AND proposed targets are idle RSS at least 30% below baseline (compare total incremental process trees), p95 local input dispatch under 50ms, recovery within 10s after helper restart or USB reconnect.
- AND targets are provisional until baseline measurement; failures block default migration or require explicit revised acceptance.
