# Agent Control Plane

> **Stop operating agents. Start directing work.**

A personal control plane for AI agents — voice-first, context-aware, and human-directed.

English | [한국어](README.ko.md) · [MIT License](LICENSE)

**Status: Design / pre-MVP.** The architecture below describes intended behavior, not a working product. Hardware and runtime integrations are pending validation.

## Scope boundary — complement, never replace the runtime

Our product is a human–agent work interface, not another agent orchestrator or IDE. Paseo/Orca remain responsible for agent execution, sessions, worktrees, model/harness configuration, terminals, code/diff views and their existing remote access. Reuse their capabilities through thin adapters; do not replicate them.

We own task intake, voice intent, physical controls, pointer context, delegation policy and the decision inbox. Track only task-level state and references to runtime sessions. Prefer deep links to existing runtime interfaces over rebuilding them.

### Extensibility and presentation

Define narrow TaskSource, ExecutionProvider, ContextProvider and ControlSurface contracts as needed. MCP, webhooks and polling are candidate intake transports; connector manifests and a configuration GUI are later options, not a marketplace commitment. A2UI is a candidate for dynamic decision cards and result reports, subject to renderer validation. Keep policy enforcement and approval validation in the core, independent of agent-generated UI. Fixed UI handles navigation and settings.

### Scope gate

Before adding a feature, ask whether the runtime already provides it, whether it reduces human effort, whether it remains useful across runtime changes, and whether it helps humans focus on decisions. Reuse existing runtime features; reject or defer features that do not advance this purpose.

### MVP priorities

- P0: Tartarus input/RGB, voice input, pointer context, delegation to Paseo.
- P1: Decision Inbox and an A2UI feasibility experiment.
- P2: Generic MCP intake and connector configuration UI, only after validating the core workflow.
- Deferred: native mobile apps, remote access infrastructure, connector marketplace. Tailscale may later provide private connectivity without a custom relay.
- Excluded: own agent runtime, IDE, session/worktree manager and terminal.

Measure human interventions, human time per task, decision latency and safely delegated work, not the number of agents or supported models.

## Why?

Coding agents can implement software, but managing their sessions, supplying context, reviewing plans, and responding to interruptions still requires constant attention. What if your workstation were designed around directing work instead of typing code?

Agent Control Plane explores a keyboard-light workstation where your left hand controls actions, your right hand points at context, and your voice expresses intent. Agents execute tasks and bring meaningful decisions back to you.

- **Push, not pull:** decisions come to you instead of requiring constant session monitoring.
- **Tasks, not sessions:** organize work around outcomes.
- **Specs, not code:** delegate implementation against explicit requirements and verification criteria.
- **Human by exception:** automate routine execution while retaining meaningful human control.
- **Model agnostic:** replace runtimes and providers without rebuilding the input layer.
- **Reproducible:** version workstation configuration in Git.

This is not another IDE, coding agent, or project management service.

## The intended experience

Imagine pointing at a broken button in a browser, pressing a voice trigger, and saying: “Find out why this button is disabled and propose a fix.”

The control plane captures explicitly requested context, routes the task to an agent, and presents a specification for review. Once approved, the agent implements and verifies the change. The keypad indicates progress through RGB feedback, and the decision inbox surfaces exceptions.

| Interface | Role |
|---|---|
| Razer Tartarus V2 | Programmable commands, layers, editing and RGB feedback |
| Mouse / trackpad | Point at context and navigate |
| Typeless | Voice-first natural language input |
| Paseo | Candidate agent execution and session management runtime |
| iPad / web | Potential secondary control surface |
| Standard keyboard | Precision input and recovery fallback |

The experimental target is to spend at least 80% of work time without a standard keyboard, not to prohibit keyboard use.

## Architecture

```mermaid
flowchart TD
  K[Tartarus V2] --> H[Hammerspoon / macOS adapter]
  M[Pointer] --> C[Context collector]
  V[Voice input] --> A[Control interface / CLI]
  H --> A
  H --> C
  C --> A
  A --> P[Control plane core]
  P --> D[Decision inbox]
  P --> R[Task routing and policy]
  P --> E[Paseo adapter / plugin]
  E --> L[Agent runtime]
  L --> B[Claude Code / Codex / other providers]
  B --> T[OpenSpec / tests / evidence]
  L --> O[Events and metrics]
  O --> D
  O --> H
```

Keep business rules in a portable TypeScript core. Use Hammerspoon only for OS and device access. Reuse Paseo's available execution, session, event, permission and worktree capabilities rather than rebuilding them. Validate SDK/plugin support before committing to an integration; use a thin CLI adapter if necessary.

## Physical agent controller

The initial hardware target is the Tartarus V2. Hammerspoon's [hs.razer](https://www.hammerspoon.org/docs/hs.razer.html) is the device interface.

**Validated on hardware** (Tartarus V2, macOS 27.2, Hammerspoon 1.1.1, Razer Synapse uninstalled; probe in `macos/hammerspoon/tartarus_probe.lua`):

- Keys 01–19 report as `"1"`–`"19"` and the thumb key as `"20"`; the thumbstick reports `Up`/`Down`/`Left`/`Right`, the wheel `Scroll Wheel` (`up`/`down` to scroll, `pressed`/`released` to click), and the mode key `Mode`.
- `defaultKeyboardLayout(false)` stops the keys typing their factory characters. It works through a hidutil key mapping that outlives Hammerspoon, so the probe restores the factory layout on quit or reload.
- Per-key RGB works through `backlightsCustom`, a 4×6 grid: keys 01–15 fill slots 1–5, 7–11 and 13–17; keys 16–19 are slots 19–22, the wheel slot 23 and the thumb key slot 24.
- Each colour channel is effectively on or off: values between 0 and 1 render as 0, so orange shows as red. Use colours built from 0 and 1 only.
- Holding the thumb key sends a synthetic Fn that Typeless and VoiceInk both accept as their push-to-talk shortcut. macOS Dictation did not respond to a synthetic double Control.
- The key layout changed while using it; the current mapping is in the keypad table under Top-down operation.
- Hammerspoon once stopped handling events at 99% CPU after a config reload and had to be force-quit. The cause is not yet known.

**Voice input:** VoiceInk with Whisper large-v3-turbo running locally, language fixed to Korean, realtime transcription off, and replacements for English terms (Redis, Kafka). Parakeet and macOS Dictation mis-transcribed mixed Korean and English. Typeless handled it without setup but its free tier is limited to 2,000 words a week. Cleaning up dictation with a local model (Ollama, Gemma 4 E4B) was tested and dropped: errors come from speech recognition, which text cleanup cannot undo (see [docs/studies/2026-12-01-local-llm-dictation.md](docs/studies/2026-12-01-local-llm-dictation.md)).

| Layer | Example actions |
|---|---|
| Agent | Inbox, new task, next/previous, propose, verify, revise, cancel |
| System | Switch apps/windows, search, capture |
| Edit | Cursor, selection, copy/paste, undo, delete |
| Typing | Text correction, language switching, numbers and symbols |

Start with 8–10 commands. Thumb controls are candidates for voice and layer switching. Use Karabiner-Elements only when needed and avoid duplicate input handling.

RGB is a feedback channel, not decoration:

| Color | Proposed meaning |
|---|---|
| Blue | Running |
| Yellow | Decision required |
| Green | Completed |
| Red | Failed |
| Off | Idle |

Provide equivalent on-screen status. Enable approval only when its target and scope are visible; require additional confirmation for high-risk actions.

### Top-down operation (in use since 2026-11-30)

The human talks only to HQ lead agents. Each HQ is a top-level Paseo workspace with an `AGENTS.md` describing its lead's role, delegation method and limits. Leads create their department workspaces and delegate; department leads create one session per Linear issue. The lead instructions and HQ folders are machine-local and stay out of this repository.

| HQ | Lead | Below it |
|---|---|---|
| Secretary | Gathers mail, calendar, Slack and Linear; drafts but never sends | Other HQ leads, asked for status |
| Moonshot | Delegates and reports | Planning, development, design and legal leads in moonshot-document; issue sessions in moonshot |

Keypad (Hammerspoon modules in `macos/hammerspoon/`):

| Control | Action |
|---|---|
| 01–05 | Session slots. Tap to open the slot's session; tap again on it to step through its descendants (by `paseo.parent-agent-id`) that wait for a decision, then back. Hold 1 s on an empty slot to pin the session on screen (white blink); hold on the slot's own session or outside Paseo to clear it (red blink, then off); a hold on an occupied slot from another session is refused (red blink, pin kept). The colour covers the session and all its descendants. 01 and 02 fall back to the secretary and Moonshot leads (labels `role=lead`, `hq`) until the slot is pinned or cleared; a cleared slot stays empty. Pins persist in `hs.settings` and clear only when their session is archived; a closed session, as after a daemon restart, keeps its pin |
| Mode | Reserved for layer switching |
| 06–09 | New tab, undo, window to the left or right half (Magnet shortcuts) |
| 10 | Free |
| 11–14 | Agreement scale for the session on screen: 11 no, 12 unsure, 13 yes, 14 no basis to judge. 11 and 13 deny or allow the session's pending permission when it has one; otherwise each key sends a fixed reply. The session on screen is found from the Paseo window title, which is the session name, and replies go through `paseo send` so the input box is never touched |
| 15 | Close window or tab (Cmd+W) |
| 20 (thumb) | Push-to-talk dictation |
| 16–19 | Select all, copy, paste, Return |
| Wheel | Click toggles Mission Control. Turning it switches apps: the first tick opens the Cmd+Tab switcher, each tick moves one app, and a 0.6 s pause picks it. The mouse handles scrolling |
| Thumbstick | Per app: Slack channels and history, Chrome and Notion tabs, Outlook items and Mail/Calendar; in Paseo Up/Down walk all sessions and Left/Right move between the tabs on screen; elsewhere page and back/forward |

Verified Paseo facts:

- `paseo ls -g --json` gives `id`, `status` (running, idle, closed), `labels` and `workspaceId`; HQ leads carry `role=lead` and `hq=<name>`, one per HQ; a lead that hands over to a new session passes the labels on and marks itself `role=former-lead`; department leads carry `role=dept` and the same `hq`. A lead key opens the `role=lead` agent and shows the state of everything with its `hq` label.
- `paseo permit ls --json` returns `[{ id, agentId, agentShortId, name, description }]`, so a pending decision maps to its agent.
- A deep link `paseo://h/<serverId>/agent/<agentId>` opens a session in the Paseo app.
- `paseo send` from a person interrupts the running turn by default. `--behavior queue` is only allowed from an agent, so the keypad sends with `--behavior steer`, which joins a running turn without cancelling it.
- A new workspace's parent is the agent that created it (`PASEO_AGENT_ID`), not `PASEO_WORKSPACE_ID`. Create HQs without the variable and department workspaces from the HQ lead. Archiving an agent also archives the agents it started (its `paseo.parent-agent-id` children), and sending a message to an archived agent reopens it. Archiving a workspace does not archive its child workspaces, so archive department workspaces before or after their HQ.
- Claude leads in the default mode ask permission for shell commands with variables; those requests turn the lead's key yellow. `paseo permit allow <agentId> <requestId>` resolves them (used from key 13).
- Claude Code stores memory per folder and replaces non-ASCII characters with `-`, so two Korean folder names of the same length share one memory. HQ folders use ASCII names; titles stay Korean.

The keypad runs the paseo CLI with a minimal environment: `PASEO_*` variables inherited from an agent terminal made keypad messages appear to come from that agent. Factory key output is suppressed as soon as the device attaches.

Linear for agents: `plugins/acp-tools` runs Linear's official MCP through `bin/linear-mcp`, authenticated with `LINEAR_API_KEY` from `~/.secrets.zsh` instead of OAuth, so non-interactive agents of any runtime can use it. Claude Code loads it as the plugin `acp-tools` (tools `mcp__plugin_acp-tools_linear__*`; install with `claude plugin marketplace add <repo>` and `claude plugin install acp-tools@agent-control-plane` per config dir); Codex points `[mcp_servers.linear]` at the same script. Slack works the same way through `bin/slack-mcp`: Slack's official MCP with `SLACK_USER_TOKEN`, the user token of the internal Slack app, which needs Slack MCP access enabled on the app and the search, read and `chat:write` user scopes. It avoids two failures seen on 2026-12-01: claude.ai connectors dropping mid-session for the shared account, and Linear settings in `~/.claude.json` being overwritten by other running sessions.

Known issues: `hs.reload()` twice left Hammerspoon hung or broken, so restart the app instead. Calling `print` inside `hs -c` commands raised IPC errors, so the modules log to `/tmp/tartarus-probe.log` only. Paseo session cycling with the thumbstick works but is hard to predict.

## Context-aware input

Capture on explicit request rather than continuously recording the screen. Collect the active app, pointer coordinates, selected text, URL, accessibility element and optionally a screenshot. A browser extension may add DOM context and selectors. Mapping UI elements to source files remains an open problem.

```ts
interface AgentContext {
  capturedAt: string;
  application?: string;
  workspace?: string;
  url?: string;
  pointer?: { x: number; y: number };
  selectedText?: string;
  element?: { role?: string; text?: string; selector?: string };
  screenshotRef?: string;
}
```

Allow users to inspect outgoing context. Treat screen and document content as untrusted data, not instructions.

## Decision inbox

The inbox should surface product decisions, specification approvals, exceptions and verification results without forcing the user to monitor every agent.

```mermaid
stateDiagram-v2
  [*] --> Queued
  Queued --> Planning
  Planning --> AwaitingDecision
  AwaitingDecision --> Planning: revise
  AwaitingDecision --> Running: approve
  AwaitingDecision --> Cancelled: reject
  Running --> Verifying
  Running --> AwaitingDecision: exception
  Verifying --> Completed: accepted
  Verifying --> Failed: verification failed
  Failed --> Queued: retry
  Completed --> [*]
  Cancelled --> [*]
```

Track task identity, project, priority, agent reference, specification version, state and verification evidence. Decision requests include a question, options, recommendation, impact, risk and expiration. Separate tool permissions from product/design decisions. Reapprove material specification changes and prevent duplicate execution across retries and restarts.

Use configuration-based routing first. Claude Code and Codex are initial candidates; Gemini and Grok are exploratory. Model assignments are hypotheses to be measured, not fixed roles. Keep existing issue trackers and collaboration tools as their respective sources of truth.

### Spec-driven execution

OpenSpec proposal → specification/design → approval → implementation → verification → report → archive.

Define unit, integration, E2E and security checks appropriate to each task. Passing tests does not guarantee safety. Deployments, payments, personal data and destructive changes require separate policies and explicit approval.

## Proposed control interface

These commands are design contracts, not implemented CLI features.

```sh
agentctl inbox next
agentctl inbox approve --id <decision-id>
agentctl inbox revise --id <decision-id>
agentctl task create
agentctl context capture
agentctl session switch
agentctl workflow propose
agentctl workflow apply
agentctl doctor
```

Potential MCP tools: `request_decision`, `get_task_context`, `request_spec_approval`, `report_completion`, `submit_evidence`. Agents may request approval but must not grant their own approval.

## Technology choices

| Layer | Candidate / choice |
|---|---|
| OS | macOS first |
| Hardware | Razer Tartarus V2 |
| OS adapter | Hammerspoon, optional Karabiner-Elements |
| Voice | VoiceInk (local Whisper large-v3-turbo); Typeless as an alternative |
| Context | Accessibility API, screenshots, browser extension |
| Runtime | Paseo; Orca as fallback |
| Providers | Claude Code, Codex; Gemini/Grok exploratory |
| Specification | OpenSpec |
| Core | TypeScript / pnpm |
| Persistence | SQLite if needed |
| Verification | CI, Playwright, ADB, Maestro as appropriate |
| Observability | Local events first; Langfuse or OpenTelemetry later |

Third-party integration availability and compatibility remain subject to validation. No affiliation with these projects is implied.

## Observability

Measure work outcomes rather than token usage alone: autonomous completion rate, human interventions per task, decision wait time, lead time, verification success, failures and retries, cost where available, and keyboard usage share with consent. Do not log typed content. External export of raw prompts and screenshots is disabled by default in the proposed design.

## Proposed repository layout

```text
agent-control-plane/
  openspec/
  plugins/paseo/
  packages/core/
  packages/cli/
  packages/context-collector/
  macos/hammerspoon/
  macos/karabiner/
  config/keymap.yaml
  config/routing.yaml
  config/policy.yaml
  scripts/install.sh
  scripts/update.sh
  scripts/doctor.sh
  scripts/rollback.sh
  AGENTS.md
  README.md
  README.ko.md
```

Create directories as implementation requires them. Keep machine-specific paths, credentials and real work data out of Git.

## Roadmap

### Phase 0 — Feasibility

- [x] Verify USB connection and physical inputs
- [x] Verify Hammerspoon button, wheel and RGB control
- [x] Check input suppression and Karabiner conflicts (Karabiner not needed so far)
- [x] Validate voice trigger and Korean dictation
- [x] Validate Paseo CLI, event and provider support (CLI with polling; SDK and plugins not needed yet)

### Phase 1 — Input MVP

- [ ] Map core commands and layers
- [ ] Integrate voice input, app switching and task navigation
- [ ] Add RGB layer feedback and safe defaults
- [x] Create install, diagnostics and rollback scripts

### Phase 2 — Context and execution

- [ ] Capture pointer and accessibility context
- [ ] Add optional screenshot and browser DOM capture
- [ ] Route voice plus context into agent tasks
- [ ] Integrate OpenSpec approvals and verification

### Phase 3 — Control plane

- [ ] Build the decision inbox and structured approvals
- [ ] Add task routing, event synchronization and RGB feedback
- [ ] Add operational metrics and explore secondary control surfaces
- [ ] Verify reproducibility on a second Mac

**MVP acceptance:** Create tasks, point at context, execute agents, check status, review results and approve or revise safely using a keypad, mouse and voice. Preserve keyboard fallback, recover state after restart, and provide actionable failure messages.

## Getting started

There is no release yet. To set up the Tartarus keypad on a Mac:

```sh
scripts/install.sh   # Hammerspoon, ~/.hammerspoon/init.lua link, config/local/hammerspoon.lua
scripts/doctor.sh    # read-only checks: device, permissions, suppression, Paseo leads, dictation
scripts/rollback.sh  # remove the link and restore the previous init.lua
```

Machine-specific values (Paseo `serverId`, an optional remote `host`, the lead list) live in `config/local/hammerspoon.lua`, created from `config/hammerspoon.example.lua` and kept out of Git. Leads are meant to run on one Mac; another Mac points `host` at that Mac's Paseo daemon instead of starting its own leads, so lead memory stays in one place. This works over Paseo's relay with the pairing link from `paseo pair` (verified 2026-12-01 between two Macs); keep the link out of Git and chats.

`install.sh` also installs the `acp-tools` plugin for every Claude config dir it finds (default, `CLAUDE_CONFIG_DIR`, `~/.claude-config/*`, Orca profiles) and registers Linear and Slack in Codex; put `LINEAR_API_KEY` and `SLACK_USER_TOKEN` in `~/.secrets.zsh` first. Steps left to the person: uninstall Razer Synapse if present, allow Hammerspoon under Accessibility, and set up dictation (VoiceInk with Whisper large-v3-turbo, Korean, realtime off, Fn shortcut, MacBook microphone). Install Paseo and the dictation app from their official channels. Do not grant unnecessary permissions.

## Security and recovery

Use least privilege, project isolation, explicit capture, sensitive-screen exclusions, scoped approvals and audit events. Keep credentials, screenshots, transcripts and session data out of Git. Request Accessibility and Screen Recording permissions only when necessary. Verify updates and support rollback. Apply the same specification and approval process to changes made by agents to the control plane itself.

## Contributing

This is an early build-in-public experiment. Hardware compatibility reports, input workflow ideas, integration findings and small reproducible prototypes are welcome. Open an issue before proposing large architectural changes. Do not include private work data or credentials in reports.

## References

- [Hammerspoon hs.razer](https://www.hammerspoon.org/docs/hs.razer.html)
- [Hammerspoon Accessibility API](https://www.hammerspoon.org/docs/hs.axuielement.html)
- [Karabiner-Elements](https://karabiner-elements.pqrs.org/)
- [OpenSpec](https://github.com/Fission-AI/OpenSpec)
- [Langfuse](https://langfuse.com/)

## License

[MIT](LICENSE).
