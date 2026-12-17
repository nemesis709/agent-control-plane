# Keypad Orca adapter

## Why
The running keypad (the Swift helper `acp-keypad`) reads state, opens sessions and answers permits through Paseo only. It should also work with Orca, and on a Mac without Paseo.

Owner goal for stage 1: move between sessions, and show session state in the keypad's colours. Nothing else is needed for stage 1.

Daily use supports this: slots and the thumbstick are the keys that matter, and a waiting session needs a signal that is hard to miss (design.md, Reasons from use).

## Stages
- **Stage 1, movement and colour:** keys 1-3 open the Home Chats of three configured bots, a second tap steps to the bot's workspaces where an agent waits; keys 4-5 hold a pinned workspace; the thumbstick moves between tabs and workspaces; keys 1-5 show state. Keys 11-14 insert a decision phrase (reject, hold, approve, N/A) into the chat composer in front without sending, key 6 accepts the composer's suggestion, and new tab moves from 6 to 10.
- **Stage 2, acting on a session:** allow and deny by typing `1` or Escape into the Orca terminal in front (owner idea, replaces guarded option H), a key to jump to the longest-waiting agent.
- **After stage 1 (owner decisions):** Mode held with 1-4 chooses an option of the question on screen, and keys 1-3 open the bot's item that waits for the person before its Home Chat.
- **Stage 3:** new task, second Mac, other hosts.

## Decisions
- One runtime provider at a time, chosen in configuration (paseo or orca; default paseo). No mixing on one keypad.
- The Orca provider lives in the Swift helper and calls the public `orca` CLI directly. This replaces the earlier decision to put it in the TypeScript bridge: a one-shot command has no connection to lose, and stage 1 needs only four kinds of command.
- The keypad acts only on what is in front of the person. It types only while Orca is in front and a chat composer (stage 1) or terminal (stage 2) has focus, and it never answers a session in the background.
- Phrases are inserted; the person sends them. Only Mode with 1-4 answers, only a question on screen, and only when the accessibility tree shows that it takes the number; otherwise it types nothing.
- No private runtime RPC, no reading of Orca's files, no plugin.
- Stale state is shown as stale (white), never as idle.
- Do not build an orchestrator, session manager or approval UI of our own. Orca stays the place where the person reads and decides.

## Owner decisions
Stage 1 goes ahead with the recommended choices: one yellow for every waiting state, blinking for its first 30 s; green above blue; phrases inserted but not sent. Keys: 11 reject, 12 hold, 13 approve, 14 N/A, 6 Tab, 10 new tab, 18 paste unchanged. Wording is in design.md.

Still open: asking Orca for public commands to answer a permission and to open a worker chat. Whether the helper may move the focus to the item it opened, so that Mode with 1-4 always works right away (design.md, Focus after opening).

## Baseline
Orca 1.4.312 and its CLI on one Mac. The Swift helper's source was not in the repository before; a commit of its own imports it so later changes can be reviewed.

## Evidence and limits
Opening commands, shortcuts and typing were tried on a real screen, typing only into test inputs (design.md, Appendix C). design.md lists what is not verified.

## Impact
`macos/native` (provider protocol, Orca provider, testable core target) and `config/local/keypad.json` (`provider`, bot ids). The gateway, the Paseo path and the Hammerspoon scripts do not change. No new network listener.
