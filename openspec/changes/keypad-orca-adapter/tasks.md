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

Open questions in yellow
- [x] Check what can be read: chat cards in `worktree ps`, item questions in `bot item list`, `bot asks` not from outside.
- [x] Item questions turn keys 1-3 yellow, over working, until answered or snoozed. Unit tests; run without the keypad; CPU measured.
- [x] Owner on the device: a bot's key is yellow while a question is open.
- [x] Owner decided: Mode with 1-4 answers the question on screen; bot keys open waiting items.

Answering and opening questions
- [x] Find the marks of both question kinds in the accessibility tree.
- [x] Mode with 1-4: check, count limit, notices, no leak into movement. Unit tests; tried on an own chat question.
- [x] Keys 1-3 open waiting items, longest wait first, then waiting chats, then home. Unit tests; item link and the round tried on screen.
- [x] Owner on the device: a bot key opens the item to answer, and Mode with 1-4 answers.
- [x] Owner decided: a bot key that opened an item also moves the focus to it.
- [x] Move the focus only after the number on screen is confirmed. Unit tests; tried on screen; draft and an open Hangul syllable kept.
- [ ] Not recorded one by one on the device: yellow staying after reading and clearing after the answer, chat card and item question separately, the whole round of a bot key, Mode with 1-4 at once after the bot key.

Stage 2: acting on a session
- [ ] Allow and deny by typing `1` and Escape into the focused Orca terminal; test on an own Claude Code terminal, including the Edit menu and no menu.
- [ ] Jump to the longest-waiting agent (key to be chosen).
- [ ] Look at a real question and a real permission in a chat; split the colours if the fields allow it.

Stage 3
- [ ] New task; second Mac via --environment; replace typing when Orca ships a public approval command.
- [ ] After acceptance: remove the Paseo provider, bridge and Hammerspoon fallback, and make orca the default (owner approval first).
