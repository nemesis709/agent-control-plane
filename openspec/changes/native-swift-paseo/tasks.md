# Tasks (not implemented)

- [ ] Obtain design approval; inventory current keymap and permissions on both Macs.
- [ ] Record Hammerspoon baseline: idle and active RSS/CPU, input latency, crashes, subprocess count, sleep/wake.
- [ ] Swift PoC: enumerate Tartarus, decode all inputs, suppress only device events, render per-key RGB, reconnect.
- [ ] In the PoC, test input while another app holds Secure Event Input, and repeated RGB updates for USB connection leaks.
- [ ] Verify no normal keyboard interference and recovery after forced exit.
- [ ] Port existing keymap, slots, voice, navigation and overlay with parity tests.
- [ ] Harden TypeScript bridge: schema validation, bounded queues, freshness, exact permission target, reconnect and uncertainty handling.
- [ ] Pin compatible SDK and commit lockfile; verify local and remote daemon, no agent identity leakage.
- [ ] Add local IPC, LaunchAgent supervision, install/doctor/rollback; verify TCC and signing.
- [ ] Run unit tests for input mapping, state reducer, protocol, stale approvals and duplicate command prevention; fake runtime integration tests.
- [ ] Run physical acceptance and 24h paired soak on both Macs; document evidence.
- [ ] Switch default only after acceptance; keep rollback and defer Orca adapter.
