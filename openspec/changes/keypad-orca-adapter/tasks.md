# Tasks

Done
- [x] capability map, read-only command shapes, bot and Home Chat ids.
- [x] approval spike on own test sessions (design.md Appendix A, B).
- [x] import the Swift helper source as a baseline; it builds.
- [x] stage 1 redesign from daily use.

- [x] owner decisions and screen test (design.md Appendix C).

Stage 1: movement, colour and decision phrases
- [x] `KeypadCore` target: parse `worktree ps`, choose the colour per slot, choose the next target for a repeated tap, staleness. Unit tests with fixtures stripped of titles and messages.
- [x] Provider protocol; today's Paseo code behind it with no behaviour change.
- [x] Orca provider: poll every 5 s without overlap, 4 s timeout, poll after a key, pause while locked, absolute CLI path.
- [x] Keys 1-5, thumbstick, key 6 Tab with focus recovery, key 10 new tab.
- [x] Colours: white for stale, red for failure, blink for new yellow; resend an unsent frame; filter the lock screen and short secure input.
- [x] Decision phrases 11-14, only with the chat composer focused, with the retry for an unfinished syllable. Unit tests for the focus decision.
- [x] `provider` setting, default paseo, separate pins.
- [ ] Measure CPU for one hour of polling.
- [x] Owner on the device: moving with keys 1-3, pinning on 4 and 5, the thumbstick, phrases on 11-14, Tab on 6.
- [ ] Not confirmed on the device yet: stepping to a waiting workspace, each colour, Orca quit and restart, unlock, unplug.

Open questions in yellow (branch on top of stage 1)
- [x] Check what can be read: chat cards in `worktree ps`, item questions in `bot item list`, `bot asks` not from outside.
- [x] Item questions turn keys 1-3 yellow, over working, until answered or snoozed. Unit tests; run without the keypad; CPU measured.
- [ ] Owner on the device: the key is yellow with an open item question, stays after reading, and clears after the answer.
- [x] Owner decided: Mode with 1-4 answers the question on screen; bot keys open waiting items.

Answering and opening questions (same branch, not pushed)
- [x] Find the marks of both question kinds in the accessibility tree.
- [x] Mode with 1-4: check, count limit, notices, no leak into movement. Unit tests; tried on an own chat question.
- [x] Keys 1-3 open waiting items, longest wait first, then waiting chats, then home. Unit tests; item link and the round tried on screen.
- [ ] Owner on the device: Mode with 1-4 on a chat question and on an item question, and the round of a bot key.
- [x] Owner decided: a bot key that opened an item also moves the focus to it.
- [x] Move the focus only after the number on screen is confirmed. Unit tests; tried on screen; draft and an open Hangul syllable kept.
- [ ] Owner on the device: bot key, then Mode with 1-4 at once.

Stage 2: acting on a session
- [ ] Allow and deny by typing `1` and Escape into the focused Orca terminal; test on an own Claude Code terminal, including the Edit menu and no menu.
- [ ] Jump to the longest-waiting agent (key to be chosen).
- [ ] Look at a real question and a real permission in a chat; split the colours if the fields allow it.

Stage 3
- [ ] New task; second Mac via --environment; replace typing when Orca ships a public approval command.
- [ ] After acceptance: remove the Paseo provider, bridge and Hammerspoon fallback, and make orca the default (owner approval first).
