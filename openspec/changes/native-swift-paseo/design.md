# Design

## Boundaries
Tartarus -> Swift native helper (IOHIDManager, CGEventTap where needed, AXUIElement, AppKit) -> local IPC -> TypeScript bridge -> Paseo SDK -> configured daemon. Reverse path publishes snapshots to RGB. Swift owns device lifecycle, physical key mapping, OS actions and overlay; TypeScript owns runtime state normalization and command validation. Existing gateway remains independently supervised. Use user LaunchAgents, not root daemons, with restart throttling and explicit uninstall. App bundle/signing and TCC permissions must be validated; do not assume a background helper inherits Accessibility/Input Monitoring.

## Migration
First reuse existing JSONL bridge via persistent stdio for hardware PoC; production target Unix domain socket in a user-owned 0700 directory, socket 0600, bounded frames and queues. Verify peer identity where supported. No TCP listener. Version protocol and negotiate capabilities. Use snapshots with connection generation, sequence and freshness; reconnect invalidates previous snapshot until full resync. Coalesce RGB updates, never block HID callbacks on SDK or UI. Use bounded serial command handling per target, explicit result IDs, timeouts, and no automatic replay of uncertain mutations. No CLI fallback for uncertain approval/send. Read-only fallback or explicit user retry only.

## Hardware
Inventory actual key, wheel, thumbstick, mode and RGB behavior in tartarus_probe.lua, thumbstick_nav.lua and agent_control.lua before porting. Test device-specific HID reports and suppression without affecting normal keyboard/mouse. Consult https://www.hammerspoon.org/docs/hs.razer.html and upstream source/license; do not copy incompatible code. Restore safe input behavior on disconnect or helper exit; verify sleep/wake and hotplug. Maintain current slot pinning, long press, descendant navigation, quick replies, decision keys, voice trigger, layers and system actions. Use NSWorkspace for existing Paseo deep links; do not infer visible session solely from last opened ID.

## Runtime
Pin SDK version and lockfile after checking installed daemon compatibility (baseline 0.18.2 is historical evidence, not a current version mandate). Keep subscription and periodic reconciliation, bound list refreshes and resubscribe after reconnect. Existing bridge does not validate permission IDs itself and daemon may report success for unknown IDs: require fresh authoritative pending request for exact host/agent/request, visible target, explicit human action, reject stale/ambiguous requests. Distinguish tool permissions from product decisions; no self-approval. Separate read-only state from mutations. Validate remote SDK authentication, pairing and host identity on second Mac; keep existing CLI read-only path until proven. Never silently switch target hosts. Keep credentials out of logs and Git.

## Observability
Record aggregate RSS, CPU, input latency, dropped/duplicate events, restart count, reconnect time, snapshot age, queue depth; no typed text, prompts or screenshots. Use identical workload and machine for baseline and candidate. Profile Hammerspoon before replacement to distinguish Lua, timers, subprocesses and HID causes.

## Rollback
Feature flag selects exactly one hardware owner. Stop native helper before enabling Hammerspoon; preserve config/pins and original install path. Never run two input interceptors concurrently. doctor reports permissions, device ownership, bridge connectivity, SDK compatibility and stale state. Rollback must not replay commands.
