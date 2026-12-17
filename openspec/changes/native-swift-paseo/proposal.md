# Native Swift control surface and Paseo runtime consolidation

## Why
The Tartarus is a primary work input. The owner reports Hammerspoon lag, occasional exits and high memory use. Reduce input interruption and preserve the existing agent workflow.

Observed causes so far (2026-12-03 to 12-04, one Mac, Hammerspoon 1.1.1, macOS 27.2.1):
- USB connection leak: every hs.razer backlight call opens the device and leaves connections behind; after a few thousand calls opening the device blocks the main thread and the keypad freezes. Only a new process frees them. Mitigated in Lua by relaunching after 200 calls while idle, with the count kept across config reloads (macos/hammerspoon/tartarus_probe.lua).
- Process crash: Hammerspoon exited on 2026-12-04 16:22 with EXC_BREAKPOINT in CFRelease on the main dispatch queue. Likely in hs.razer but not proven.
- Secure Input: while another app holds Secure Event Input (a focused Chrome password field), keypad buttons stop reaching Hammerspoon and the factory key output types into the focused app, while the scroll wheel keeps working. IOHIDManager in a Swift helper is blocked as well: on 2026-12-08, with Secure Event Input held for 25 s, the Swift probe received no keypad input (owner pressed keys 1-3 throughout).
- Slot pins: a pin was cleared when one session list after a restart omitted a live session. Fixed in Lua by confirming with paseo inspect.

The first two are tied to hs.razer and are the main reason to own the device in native code. The third is not solved by the migration; the helper should instead show that the keypad is blocked while Secure Event Input is on.

## Baseline
Based on main at 293cad0 (experiment/tartarus-probe merged through PR #6 on 2026-12-07, including d75e15d). gateway/README.md records local SDK verification against Paseo 0.18.2 on 2026-12-01. Remote keypad still uses CLI; gateway and bridge are separate programs. Existing bridge uses JSONL stdio, event-triggered full list refresh (150ms coalescing), 30s reconciliation, and concurrent command handling.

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
