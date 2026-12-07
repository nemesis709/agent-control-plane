# Event gateway and keypad bridge (experimental)

Two Node programs on the Paseo TypeScript SDK (`@getpaseo/client`, latest release, no lockfile). Neither listens on a network port.

## Gateway (`npm start`)

Takes Slack and Linear events for the person and hands them to the secretary HQ's intake session (`role=intake`, falling back to `role=lead`), which classifies and delegates them under its intake policy. Events are not limited to engineering work.

- **Slack:** Socket Mode with events the app receives on behalf of the person (user-scope `message.channels`, `message.groups`, `message.im`, `message.mpim`). This Mac opens an outbound WebSocket, so no public URL or signing secret is needed. Keeps DMs and group DMs others send to the person and channel messages that mention the person; the person's own messages, bots and edits are dropped. Reading the person's DMs usually needs workspace admin approval.
- **Linear:** polls issues assigned to the API key's user every `LINEAR_POLL_SECONDS` (default 300). Changes the person made are skipped. The first run starts from now.
- **Queue:** SQLite at `ACP_QUEUE_PATH`. Stores only source, type and identifiers, never message bodies. A burst of changes to one issue or thread waits as one event. Interrupted deliveries are marked `uncertain` and not replayed.
- **Delivery:** finds the receiver by the labels `role=intake` (else `role=lead`) and `hq=secretary` (`ACP_SECRETARY_HQ`), and sends only while it is idle with no pending permission. `send()` returns once the message is accepted.

Environment (keep it out of Git): `ACP_QUEUE_PATH`, `SLACK_APP_TOKEN` (xapp-, `connections:write`) with `SLACK_USER_ID` and `SLACK_TEAM_ID`; install the app with the user scopes `channels:history`, `groups:history`, `im:history`, `mpim:history`, and/or `LINEAR_API_KEY`; optional `LINEAR_POLL_SECONDS`, `ACP_SECRETARY_HQ`, `PASEO_URL`, `PASEO_PASSWORD`.

Verified on 2026-12-01 with a real Linear key: the query follows pages (169 assigned issues changed in a week across five teams, 34 left after skipping the person's own changes) and history entries come newest first. Not verified yet: a real Slack app over Socket Mode and delivery to the real secretary.

## Keypad bridge (`npm run bridge`)

Hammerspoon starts `src/bridge.ts` once (`hs.task`) and keeps it running. It pushes agent state as JSON lines on stdout (agents with pending permissions, in the shape of `paseo ls --json`) and takes `send` and `permit` commands on stdin. The keypad uses it while it is live and falls back to the paseo CLI when it is missing, stalled or exits. The bridge is local only; with a remote `host` the keypad stays on the CLI.

Verified on 2026-12-01 against Paseo 0.18.2: push updates without polling, `send` recorded as a person's message, and allowing a real permission request. The daemon also reports success for unknown permission ids, so the keypad sends only ids from the current pending list.

## Checks

`npm test` covers the event filters. `scripts/doctor.sh` warns when the installed SDK differs from the daemon version and reports whether the bridge is live.
