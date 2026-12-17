# Tasks (not implemented)

- [ ] Obtain design approval; inventory current keymap and permissions on both Macs.
- [ ] Record Hammerspoon baseline: idle and active RSS/CPU, input latency, crashes, subprocess count, sleep/wake.
- [ ] Swift PoC: enumerate Tartarus, decode all inputs, suppress only device events, render per-key RGB, reconnect.
  - 2026-12-07 done: enumerate and decode (keys 1-20 as keyboard usages, thumbstick as arrows, wheel on the mouse interface), read-only beside Hammerspoon (macos/native tartarus-hid).
  - 2026-12-08 done, owner-confirmed on the device: per-key RGB through 90-byte feature reports on the mouse interface (no new USB connection per call, about 2 ms each), and suppression through hidutil UserKeyMapping on this ProductID as hs.razer does; IOHIDManager still reports the original usages (macos/native tartarus-control).
  - Razer device mode 0x03 answers success but does not stop factory key output; not used.
  - Open: once, a control handle went stale after about 2 minutes (kIOReturnBadArgument) and a fresh open worked; the helper must reopen on failure. Reconnect and sleep/wake not tested.
- [x] In the PoC, test input while another app holds Secure Event Input (2026-12-08: blocked, 0 inputs in 25 s; native code does not avoid it).
- [ ] Watch kCGSSessionSecureInputPID and show a distinct keypad colour (and name the holding app) while Secure Event Input blocks the keypad.
- [ ] Repeat RGB updates over hours and confirm no USB connection growth.
- [ ] Verify no normal keyboard interference and recovery after forced exit.
- [ ] Port existing keymap, slots, voice, navigation and overlay with parity tests.
- [ ] Harden TypeScript bridge: schema validation, bounded queues, freshness, exact permission target, reconnect and uncertainty handling.
- [ ] Pin compatible SDK and commit lockfile; verify local and remote daemon, no agent identity leakage.
- [ ] Add local IPC, LaunchAgent supervision, install/doctor/rollback; verify TCC and signing.
- [ ] Run unit tests for input mapping, state reducer, protocol, stale approvals and duplicate command prevention; fake runtime integration tests.
- [ ] Run physical acceptance and 24h paired soak on both Macs; document evidence.
- [ ] Switch default only after acceptance; keep rollback and defer Orca adapter.
