# Native Swift control surface and Paseo runtime consolidation

## Why
The Tartarus is a primary work input. The owner reports Hammerspoon lag, occasional exits and high memory use. Root cause is not yet established. Reduce input interruption and preserve the existing agent workflow.

## Baseline
Based on experiment/tartarus-probe at 4838f270aedb5e079dce9d5a3d7f1fa7c7525791, not main. gateway/README.md records local SDK verification against Paseo 0.18.2 on 2026-12-01. Remote keypad still uses CLI; gateway and bridge are separate programs. Existing bridge uses JSONL stdio, event-triggered full list refresh (150ms coalescing), 30s reconciliation, and concurrent command handling.

## Decisions
- Swift user-session native helper replaces Hammerspoon incrementally, subject to hardware acceptance.
- Paseo is the sole supported runtime for this change; retain a narrow provider boundary, defer Orca implementation. Official SDK is preferred; preserve existing deep links and runtime UI. Do not build an orchestrator.
- Keep TypeScript gateway, Slack/Linear intake and existing secretary routing. Do not migrate business logic to Swift.
- Preserve Hammerspoon as rollback until parity and soak gates pass.
- No new external network listener, remote relay, IDE or session manager.

## Evidence and limits
Existing SDK behavior is documented in gateway/README.md and gateway/src/{bridge,paseo}.ts. Orca feature parity is not a prerequisite and its latest API compatibility is not established by this change. See https://paseo.sh/changelog and https://github.com/stablyai/orca/releases for release review before implementation. No physical hardware or performance test has been performed for this proposal.

## Impact
macos/native, gateway bridge, configuration, install/doctor/rollback; existing intake unchanged. User approval of design precedes implementation.
