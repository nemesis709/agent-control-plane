# Design

Owner scope for stage 1: move between sessions, and show session state as key colours. Approval keys move to stage 2. Decision phrases and the suggestion key, which type into the chat in front, are part of stage 1. Screen tests are in Appendix C and the rules below follow them.

## Baseline: no Paseo needed
The Orca provider uses nothing of Paseo, so it works on a Mac without it.
- Without Paseo the paseo provider is no fallback: its slots, session colours, replies and permits do nothing, and only the shortcuts, voice, wheel and thumbstick keys of other apps still work. A problem in the Orca provider is fixed there.
- The default stays paseo for now, because orca also needs bot ids and `provider orca` writes both. Removing the Paseo code and the default is a separate change, after acceptance on the device.

## Reasons from use
What daily use of the Paseo keypad showed, and what follows from it:
- Slots and the thumbstick are the keys that matter; decision and reply keys are rare. Stage 1 is therefore movement and colour.
- Slots are used in quick alternation, so a tap must act at once and only the last of several fast taps counts.
- Left and Right are navigation of their own, not only a step after a slot.
- A steady colour does not bring a person to a waiting session soon. A new yellow blinks.
- Turns are often short, so state has to be read every few seconds.
- The Mode key has no function that is used.
- Failures come from a separate daemon, a long-lived connection, missing permissions and Secure Input. The design removes the connection and the daemon rather than adding retries around them.

## Boundaries
Tartarus -> Swift helper (`acp-keypad`) -> provider (paseo | orca). The program that runs the keypad today is the Swift helper, not Hammerspoon; its source is imported in a commit of its own.

Changed from the first version of this design: the Orca provider lives in the Swift helper and runs the public `orca` CLI directly, one short process per poll or key. No Node bridge. Stage 1 needs one read command and three open commands, and the bridge was one of the two things that kept disconnecting. The Paseo provider keeps its bridge and CLI untouched.

Exactly one provider is active: `config/local/keypad.json` `"provider": "paseo" | "orca"` (missing means paseo). Each provider has its own pins: Paseo keeps `agentControlPlane.slots`, Orca uses `agentControlPlane.slots.orca`.

## Stage 1: keys

| Key | Orca | How |
|---|---|---|
| 1, 2, 3 | Home Chat of the first, second and third configured bot (by bot id) | `orca bot chats open <home chat id> --bot <id> --focus`, and bring Orca to the front (the command does not) |
| 1, 2, 3 while that bot has an item that waits for the person | That item; each further tap goes on to the next one, see "Opening the item that waits" | `orca://bot/<id>?botItem=<number>` |
| 1, 2, 3 tapped again while that bot's home is on screen and no item is left | Next workspace under that bot where an agent waits for a person, longest wait first, then back to the home | `orca worktree activate --worktree id:<id>`; a terminal agent then gets `orca terminal switch --terminal <handle>` |
| 4, 5 | Pinned workspace. Hold 1 s to pin the workspace on screen, hold again to clear | Pin = `worktreeId` of the `isActive` row; open with `worktree activate` |
| Thumbstick Left / Right, Orca in front | Previous / next open chat or tab of the bot or workspace on screen | Cmd+Shift+[ and Cmd+Shift+], the same keys the thumbstick sends to Paseo today. Chats closed in Orca have no tab and are not reached |
| Thumbstick Up / Down, Orca in front | Previous / next workspace that has an agent: each bot's home, then its workspaces, then the others by path | The same open commands as the slots. Orca's own Cmd+Shift+Up/Down is not used: it skips workspaces under a bot and starts a new chat in an empty one |
| Mode held with 1-4 | Option 1-4 of the question on screen; Mode alone does nothing | See "Answering questions with Mode + 1-4" |
| 10 | New tab (Cmd+T), moved from key 6 | In Orca this opens what Cmd+T is bound to |
| 15, 20, wheel, 7-9, 16-19 | Unchanged | Not runtime keys |
| 6, 11-14 | Accept the suggestion; insert a decision phrase without sending | See "Typing into the window in front" |

Rules:
- A key acts on the last good poll, so a tap costs one command, not two. After each tap the helper polls at once.
- Hold on a pinned key always clears it, whatever is on screen. A bot home can be pinned too when its bot is on key 1, 2 or 3.
- Presses made while a view is opening are not queued: only the last one opens.
- Keys 6 and 10 change only on Orca; with provider paseo every key stays as it is.
- Commands name a bot by id, which `--bot` accepts, so a rename does not break a key. Arguments reach the CLI through stdin of `/bin/sh`: Foundation's `Process` decomposes Hangul, and Orca then found neither a bot named in Korean nor a workspace with Korean in its path.
- If Orca is not running, a slot tap launches it and sends nothing else.
- The thumbstick's tab shortcuts assume Orca's default bindings. A changed binding in `~/.orca/keybindings.json` would break them.
- Limits of the public CLI: no command opens a worker *chat* inside a workspace. `worktree activate` shows the workspace with its current tab, and Left/Right does the rest. Folder workspaces cannot be activated, but bot homes open through `bot chats open`. Where most agents are chats, this matters more than `terminal switch`.

## Stage 1: colours
One source: `orca worktree ps --json`. Per agent it gives `state` (working, blocked, waiting, done), `mainAgent.outcome` (success, failure, cancellation, superseded, interruption, unconfirmed), `activity.unread` and `stateStartedAt`; per workspace `bot`, `botHome`, `isActive`, `isArchived`.

| Priority | Condition | Colour |
|---|---|---|
| 1 | Last good poll older than 20 s, or the configured bot/pin is missing | White |
| 2 | Any agent of the bot (home or its workspaces) is `waiting` or `blocked`, or the bot has an item that needs the person | Yellow, blinking for the first 30 s, then steady |
| 3 | Home Chat `done`, outcome `failure`, unread | Red |
| 4 | Home Chat `done`, unread (outcome not interruption or cancellation) | Green |
| 5 | Any agent of the bot is `working` | Blue |
| 6 | Otherwise: read, stopped by the person, or no agent | Off |
| All keys | Secure input by an app, longer than 3 s | Magenta, as today |

- **Open questions are yellow (added after stage 1).** There are two kinds, read in two places:
  - A question card in a chat: the agent is `waiting` in `worktree ps`, so stage 1 already shows it. Seen with an own test chat: the bot's key turned yellow, and cleared on a poll after the chat was closed.
  - A question on a bot's item ("Needs you"): the Home Chat says `done`, so `worktree ps` does not show it. It is read with `orca bot item list --bot <id> --status needs-you`. An item the owner snoozed does not count until its time.
  - `orca bot asks` is not used: outside the bot's own chat it refuses with "a bot lists only its own asks".
- An open question keeps the key yellow after it is read, and over green, red and blue. **Working while a question is open is yellow**: the work goes on by itself, the answer does not. The price is that a question left open for days hides green and blue on that key, and a second cause of yellow does not blink again. Snoozing the item in Orca gives the key back.
- Only keys 1-3 show item questions. A workspace or home pinned on 4 or 5 shows its agents only. Their keys also open the items, see "Opening the item that waits".
- "Waiting for a person" and "waiting for permission" share yellow. The CLI says `blocked` and `waiting` both mean a person is needed and that the choice depends on the agent, so the two words do not separate them. Splitting by `toolName`/`toolInput` is possible but unverified for chats.
- Red and green look at the Home Chat only. Workers report to their bot, not to the person, and their unread marks stay, which would keep a key green for good. A pinned workspace counts all its agents.
- Green is above blue, the reverse of today: a bot with any running worker would otherwise never show that it has answered.
- Blinking exists because a steady yellow is easy to miss. Colours use full-strength channels only; intermediate levels are not verified.

## Stage 1: reading state
- Poll every 5 s, one call at a time, with a 4 s timeout, plus once right after a key press. Three calls took 0.29 to 0.38 s and about 0.3 s of CPU each, so 5 s is about 6% of one core and 3 s about 10%. Turns shorter than 5 s may not show.
- `orca bot list` and `orca bot chats --bot <name>` every 60 s for names and Home Chat ids; only id, name, home and closed are kept.
- `orca bot item list` for the bots on keys 1-3 every 15 s, and on start, attach, wake and unlock. An answered item question clears at the next of these reads, so within about 15 s; a chat question within 5 s. A failed read keeps the last answer, because dropping the yellow would hide an open question.
- Cost, helper and its commands together, two runs of 120 s each: 7.0 and 7.1% of one core without the item reads, 11.5 and 11.5% with them every 15 s. Every 5 s would add about 13 points instead of 4.4. Work inside Orca itself is not counted.
- Stop polling while the screen is locked and poll once on unlock and wake.
- No push. The `agent.status.changed` plugin event covers agents in terminal panes only, and a bot's agents are usually chats.
- Only states, ids and counts are logged, never titles, prompts or `toolInput`.

## Stage 1: known failures, on Orca

| Failure today | On Orca |
|---|---|
| Separate Paseo daemon down | The CLI talks to the running Orca app. If Orca is closed, polls fail, keys turn white within 20 s and a tap launches it |
| Bridge disconnects | No long-lived connection or child process; a failed poll is followed by the next one |
| RGB write failures | Reopen once as today, keep the frame marked unsent and resend it after 10 s, then 20, 40 and every 60 s, and on attach, wake and unlock. Report missing Input Monitoring in plain words instead of failing reports |
| Secure input | Cannot be avoided: macOS hides the keys from every app. Ignore the lock screen and holds under 3 s; name the app for longer ones. State polling and colours keep working behind it |

## Typing into the window in front (owner idea and key decision)
Keys 6 and 11-14 type into the Orca window the person is looking at, instead of going through Orca's CLI. The person has read the question and picks the key; the helper only checks that the focused field is the right kind. No session id, no state poll, no Orca API.

One check, made on the key press: Orca is the front app, no slot is still opening, and the focused accessibility element is a chat composer (`AXTextArea`, DOM classes `ProseMirror` and one naming `data-native-chat`). Anything else types nothing and shows a notice.

| Key | Meaning | Chat composer (stage 1) | Terminal menu (stage 2) |
|---|---|---|---|
| 11 | Reject | 거절해 | Escape |
| 12 | Hold, needs more evidence | 보류. 판단할 근거를 더 가져와 줘 | Nothing |
| 13 | Approve | 승인해 | `1` |
| 14 | N/A: not in this context, or this question cannot settle it | 해당 없음. 지금 맥락이 아니거나 이걸로는 정할 수 없어, 질문을 다시 정리해 줘 | Nothing |
| 6 | Accept the composer's suggestion | Tab | Nothing |

**Phrases** are inserted at the cursor and never submitted; key 19 (Return) sends. A draft in the box is kept, so it goes out with the phrase. Insertion is one synthetic Unicode key event, not the clipboard.
- A Korean syllable still being composed swallows the event (Appendix C). If the composer's text has not changed after 0.5 s and no other key was pressed, the helper presses Right, which ends the composition, and inserts once more.

**Tab** without a suggestion moves the focus to the attach button. The helper checks the focus afterwards and presses Shift+Tab when it left the composer.

**Permission menu in a terminal (stage 2).** The `worktree ps` guard can go: it existed because the helper was choosing a target nobody might be looking at. What the person carries: `1` was "Yes" in every menu captured but is the first option of any other menu; Escape with no menu interrupts the running turn. It stays in stage 2 because agents that run as chats show no such menu.

## Answering questions with Mode + 1-4 (owner decision)
Hold Mode and press 1-4 to choose option 1-4 of the question on screen. The helper presses the number key Orca itself takes there. Without Mode, 1-4 and 11-14 keep their meaning. Terminal menus are not part of this.

It is the first key that can submit something, so a digit goes out only when the accessibility tree of Orca's focused window, read at that moment (40-85 ms), shows all of:
- Orca is the front app and no view is being opened.
- Exactly one question. A chat card has the class `native-chat-question-card-surface`, and its options are the toggle buttons in it. An item question is inside the pane `@container/item-pane`: a group whose buttons are named "1 …", "2 …" in order, followed by the field for another answer.
- The focus is not in an editable field, and is in the same pane as the question (`pane-card` for a chat, the item pane for an item). With nothing focused the page itself has the focus; a chat card still takes digits then, an item does not.
- The options are enabled (not while an answer is being sent), and the number is not above their count. The "another answer" field has the next number on an item and is not counted.

Otherwise nothing is typed and a notice says why. The marks are Orca's own class names, not a public contract: when an update renames them, the keys refuse and do not guess.

Mode and the releases:
- A key pressed with Mode belongs to the answer until it is let go, also when Mode is let go first, so 4 cannot open its pin. A key pressed before Mode keeps its own meaning.
- Mode counts as let go after attach, wake, unlock and Secure Input, where its release may have been lost.

What a digit does in Orca 1.4.312:

| | Question card in a chat | Question on an item |
|---|---|---|
| One choice | Selects, and 0.2 s later goes to the next question, or submits after the last one. Options with a preview are only focused and selected; Enter goes on | Sends at once |
| Several choices | Toggles; Enter (key 19) goes on or submits | Toggles; sent separately |
| Order of options | As the agent wrote them | The recommended one is moved to the top |

11-14 were not used for this: they mean reject, hold, approve and N/A, while the order of options is not fixed. Mode is now a modifier, so "jump to the longest-waiting agent" would need another key or a tap of Mode.

## Opening the item that waits (owner decision)
A bot key opens the bot's item that waits for the person instead of the Home Chat, also while another item is open. Each further press goes one step along this round:
1. Items that wait for the person (the same ones that make the key yellow), longest wait first.
2. The bot's workspaces where an agent waits, for example with a question card in a chat, longest wait first.
3. The Home Chat, which also shows a card of its own chat. Then again from 1.

- A press from any other view starts at the first item, or at the Home Chat when no item waits. Without waiting items the keys work as before.
- Items come before chats because the Home Chat says nothing about them, and a waiting chat can also be reached with the thumbstick.
- "Longest wait" is the event that asked the question (`question.eventId`, numbered in order), not the age of the item or its last change: an old item may have asked a minute ago, and a comment does not restart the wait.
- An answered item is skipped. The list is read again after each open and each answer, and every 15 s.
- Orca does not tell which item is on screen. The helper remembers the last item it opened and forgets it when it opens anything else. After moving inside that bot's home by hand, the next press goes on from the remembered item.
- The view changes only on a key press. New questions change the colour, never the view.

There is no CLI command that shows an item, so the helper opens Orca's own link `orca://bot/<bot id>?botItem=<number>`, addressed to Orca. The link is read from Orca's bundle and is not in its help. It reports success before the item shows, so the helper counts the view as opening for 0.7 s and takes no answer meanwhile.

**Focus after opening (owner decision).** If the item pane was not open, Orca gives it the focus. If one was already open and the focus was or lands in the chat composer, Orca leaves it there and a digit would go into the composer. So when a bot key has opened an item, the helper moves the focus to that item's pane, once, at the end of the 0.7 s. Polling, pins, the thumbstick and opening a home or a chat never move it. It sets the focus through accessibility (`AXFocused` on `@container/item-pane`) and does not click. It moves only when all of this holds:
- Orca is in front and no newer press waits to open something else.
- Exactly one item pane is on screen, and its first heading starts with the number just opened ("#12 Title"). A number elsewhere, in a link or a comment, does not count.
- No key was typed on a keyboard since the open started; whoever began to write keeps the cursor.

Otherwise the focus stays where it is. The checks of Mode + 1-4 are unchanged and run again on every press, so an item that was not confirmed still gets no digit. The draft stays in the composer. A Hangul syllable still being composed is finished, not lost or doubled.

## Stage 2: approval
- Terminal permission menu on keys 13 and 11, by typing as above. This replaces guarded option H; its guard is kept in Appendix B in case keys must ever answer a session that is not on screen.
- Jump to the longest-waiting agent, on a key still to be chosen.

### Approval options considered
| Option | Meets owner goal | Risk | Verdict |
|---|---|---|---|
| A. Focus only: decision key opens the blocked target, person answers | No | None | Covered by stage 1 movement |
| B. Press Orca's Allow/Deny via accessibility | No | Spike: hidden tabs are absent from the AX tree; terminal prompts are terminal text with no buttons; chats run Full access | Not adopted |
| I. Type `1` or Escape into the Orca terminal in front | Yes, for a terminal on screen | Person presses with the wrong menu or none on screen; Escape then interrupts the turn | Recommended, stage 2; replaces H |
| H. Guarded terminal menu answer through `orca terminal send` | Yes, for Claude Code terminal agents | Wrong-state keystroke (guarded by screen read); menu layout changes; Orca guidance on agents answering menus | Superseded by I |
| C. Ask Orca for a public `agent approvals` / `agent respond` command | Yes, cleanly | Outside our control | Recommended in parallel |
| D. Private runtime RPC (`agentSession.respondToApproval`) | Yes | Undocumented, auth unknown, breaks on release | Rejected |
| E. `orca orchestration approve/deny` | No | Coordinator-only, worker-only, needs setting | Rejected |
| G. Drop approval keys | No | None | Rejected |

## Stage 3
New task by bot handoff or worktree create; second Mac through `--environment`; sessions on other hosts.

## Paseo -> Orca capability map (checked with Orca 1.4.312)

| Keypad use | Paseo today | Orca replacement | Status |
|---|---|---|---|
| Session list and state | `paseo ls -g --json`, SDK `agents.list` | `orca worktree ps --json`: every workspace with `bot`, `botHome`, `isArchived`, `unread`, `isActive`, `parentWorktreeId`, and agents with `orcaSessionId`, `state` (working/blocked/waiting/done), `toolName`, `children`. `orca agent list --json` is the flat list | Run, shape checked |
| Lead lookup (labels role=lead, hq=…) | labels | `orca bot list --json` (id, name) and `orca bot chats --bot <name> --json` (Home Chat id). Home Chat id equals its `orcaSessionId`. Workspaces a bot created carry `bot: <name>` in `worktree ps` | Run, checked |
| Descendants (`paseo.parent-agent-id`) | label | `parentWorktreeId`/`childWorktreeIds`, `agents[].children`, `parentPaneKey`; bot ownership via `bot` | Fields seen; no populated sample |
| Pending permission list | `paseo permit ls --json` (request id, agent) | None public. Agent `state` blocked/waiting says a person is needed, without a request id; for a terminal agent `toolName`/`toolInput` in `worktree ps` carry the pending command (seen in the spike). `orca orchestration approve/deny` exist but only for a coordinator answering a dispatched worker's prompt (needs dispatch id, approval id from escalation mail, and an Orca setting) | Gap |
| Answer permission | `paseo permit allow/deny`, SDK `respondToPermission` | None public for a person. The app bundle contains runtime methods `agentSession.currentRequests` and `agentSession.respondToApproval` (private RPC, not called). Terminal agents: `orca terminal send --text 1` / Escape answers Claude Code's menu (spike) | Partial; see Approval |
| Send prompt (steer) | `paseo send --behavior steer`, SDK `send(steer)` | Chat: `orca agent send <id> <text> --now --json` returns a request id; `orca agent wait <request-id>`; `--retry-request` replays without sending twice. Terminal agent: `orca terminal send --text … --enter`, refused with `agent_prompt_blocked` while a permission menu shows | Help only (write command, not run) |
| Open session on screen | `paseo://h/<server>/agent/<id>` | Bot chat: `orca bot chats open <chat-id> --bot <name> --focus`; deep link `orca://bot/<botId>` (parser accepts a bare bot id; `session` only with an external conversation). Terminal: `orca terminal switch --terminal <handle>`. Workspace: `orca worktree activate` (no explicit focus). No deep link for a worktree or chat | Help and bundle source only; not opened |
| Which session is on screen | Paseo window title = session name | Orca window title is always "Orca". `worktree ps` `isActive` was true only on the focused bot's home. The accessibility tree shows the sidebar and the selected chat | Partly; needs spike |
| New task | `paseo run --label acp=task` | `orca worktree create --agent <id> --prompt …`, `orca agent launch`, or a handoff to a bot (`orca orchestration send --to bot:<name> --chat new`). Orca has no labels; keep the returned id locally | Help only |
| Archived check | `paseo inspect`, `paseo workspace ls` | `worktree ps` `isArchived`; `orca worktree show` fails for a removed workspace; bots are permanent | Fields seen |
| Workspace order | `paseo workspace ls` | `worktree ps` `sortOrder`/`manualOrder` | Fields seen |
| State push | SDK subscription | No CLI stream. Plugin worker events `agent.status.changed` (terminal-pane agents) and `workspace.changed` (focused workspace); `workspace.list includeStatus` gives `permission` per workspace | Docs only |

Measured: `orca worktree ps --json` 0.4-1.4 s per call, `orca agent list --json` 0.2-2.4 s.

## Verified and not verified
Verified read-only: the `worktree ps` fields and the outcome values in Orca's type definitions; call cost; `isActive` was on different workspaces in two samples, consistent with following focus; default shortcuts in Orca's renderer bundle and the local overrides; `runsInChatPrompt` set on the workspace shortcuts; the focused composer's AX role and classes. On own test sessions: Appendix A and B.

Confirmed by the owner on the device: moving with keys 1-3, pinning on 4 and 5, the thumbstick, phrases on 11-14 and Tab on 6; later also yellow for an open question, a bot key opening the item to answer, and answering with Mode + 1-4. The helper started with provider orca, with Input Monitoring and Accessibility still granted after the rebuild.

Not verified:
- Orca quit and restart, unlock and unplug on the device.
- A `blocked` or `failure` state from a chat. `waiting` was seen with a question card.
- On the device, one by one: yellow staying after reading and clearing after a real answer. The provider code ran without the keypad: a bot with an open item was yellow and bots without were not; with a stand-in answer for one bot, yellow stayed through a failed read and cleared once the list was empty.
- Reading the focused field right after Orca restarts; Orca may need accessibility switched on first.
- Mode + 1-4 on a chat card and on an item question separately. The owner's confirmation does not say which kind it was; our own tests sent digits to a chat card only.
- Mode + 1-4 at once after a bot key on the device, the case where someone types while the item opens, and an open syllable together with a real item link. The syllable was tested in a chat without an item pane.
- An item question with several choices, an item with several questions, an option with a preview, and two chats side by side. The check refuses when it sees two questions.
- Whether the marks of the cards survive an Orca update.
- Whether a blinking key is comfortable, and intermediate brightness on the native path.
- CPU over an hour of 5 s polling.
- Switching back to provider paseo on the device.

## Switching and rollback
`scripts/keypad-native.sh provider orca <bot> <bot> <bot>` writes the provider and bot ids into the checkout the LaunchAgent names and restarts the helper; `provider paseo` goes back. Paseo pins, bridge and CLI paths are untouched. To go back to the old binary, run `scripts/keypad-native.sh build` and `scripts/keypad-native.sh native` from the owner's original checkout. The switch to orca was made on the device; going back was only run against a stand-in plist and config.

## Appendix A: approval spike log (Orca 1.4.312, Claude Code 2.1.333)
Test agents ran in this worktree only, started with `orca terminal create --worktree path:<this worktree> --title kp-spike --command "claude --permission-mode default '<ask for one harmless printf into /tmp>'"`. No other session was touched; the test terminals were closed afterwards.
1. AX read, no screen change: `orca computer get-app-state --app com.stablyai.orca --no-screenshot --query <Allow|Deny|Yes|proceed|printf|kp-spike>`. While the prompt was pending in a tab not on screen, nothing matched except the tab title, the sidebar text "1 needs you" under the worktree's bot, "Needs permission" on the workspace row, and "Agent Dashboard Needs You: 1". No buttons. Orca has no xterm screen-reader mode in its bundle, and its TUI permission handling is launch flags plus text detection (`agent-approval-prompt`), not native buttons.
2. Two earlier requests were answered by hand or at the same moment as a test key, so they are not counted.
3. Clean allow: prompt seen (`worktree ps`: state waiting, toolName Bash, toolInput = the printf), `orca terminal send --terminal <h> --text 1`, file written a second later, mode stayed manual (so option 1 "Yes", not "auto mode"), state done.
4. Clean deny: prompt seen, `--text $'\x1b'` sent, screen "Interrupted · What should Claude do instead?", file not created; `worktree ps` then showed `waiting` with the old `toolInput` still set, so toolInput alone does not prove a live prompt.
5. `worktree ps` once reported `working` while the menu was on screen; the screen read is the authority before sending.

## Appendix B: menu capture (Claude Code 2.1.351)
Two own test terminals in this worktree, closed afterwards without answering.
- Bash: "Bash command", description, command between dashed rules, "Do you want to proceed?", options 1 Yes, 2 always allow access to the folder, 3 auto mode, 4 No.
- Write: "Create file", path relative to the workspace, content, "Do you want to create <file>?", options 1 Yes, 2 accept edits, 3 No. "No" is not at a fixed number and the question text differs per tool.
- Both end with "tab to amend · ctrl+x r to report unwanted prompt · esc to cancel".
- `toolInput` is the command or the absolute path, cut at about 80 characters with "…" and with line breaks flattened, so a match must ignore whitespace and allow a prefix. Edit prompts were not captured.

Guard designed for option H, not needed while the person looks at the menu: one target agent `waiting`/`blocked` with agentType claude; its `paneKey` joins one handle in `terminal list`; `terminal read --screen` returns `source: screen` whose last line is the "esc to cancel" footer, above it options numbered from 1 with one marker, a "Do you want to ...?" line and the pending command; send the number labelled exactly "Yes"; for deny require an option labelled exactly "No" and a second identical read before Escape; one answer at a time, no retry.

## Appendix C: screen test
Keys were typed only into a test chat and a test terminal made for this, both closed afterwards. Orca 1.4.312, Korean 2-set input source.

| Tested | Result |
|---|---|
| `orca bot chats open <id> --bot <name> --focus` | Opens the Home Chat with the composer focused, in about 0.8 s. With Finder in front, Finder stayed in front |
| `orca://bot/<id>` | Opens the bot and brings Orca to the front |
| `orca worktree activate` | Shows the workspace with its last tab, composer focused |
| `orca terminal switch` | Shows the terminal with its input focused (`xterm-helper-textarea`); does not bring Orca to the front |
| Cmd+Shift+[ and ] | Previous and next tab, from a chat and from a terminal; focus lands in the new tab's input. Orca shows a one-time "Terminal shortcut handled" notice |
| Cmd+Shift+] on a bot home with two open chats | Moved from Home to the second chat, composer focused. With one open chat nothing moved |
| Cmd+Shift+Up and Down | Wrap around the sidebar, skip workspaces under a bot and collapsed projects. Entering an empty workspace started a new empty chat there; closed afterwards |
| Unread | A bot home was on screen but unread while another app was in front, and read once Orca was in front |
| Question waiting in a bot chat | `done`, `success`, unread; not `waiting`. Corrected later: this was most likely an item question; a question card in a chat is `waiting` |
| `orca` in the keypad's environment | Not found by name on its PATH; `/Applications/Orca.app/Contents/Resources/bin/orca` works for `status`, `worktree ps`, `bot list` and `bot chats` |
| Phrases for 11, 12, 13, 14 | Inserted whole, after a draft too, and not sent |
| Phrase while a syllable is being composed | Lost: "하" stayed "하". After pressing Right first: "하승인해" |
| Tab with no suggestion | Focus moves to the attach button, with or without a draft; Shift+Tab brings it back |
| `1` and Escape in a terminal | Both reach the program |

Number keys and item links, with an own test chat; items were only opened and read, no digit was sent to them:

| Tested | Result |
|---|---|
| Three questions in one card: digit 2, then 1 and 2 and Enter, then 1 | Second option chosen and the next question shown; both options toggled; last answer submitted. The agent received exactly these options |
| Digit 4 with three options; digit with the cursor in the answer field | Refused, nothing typed |
| Item link from another workspace, with another item open, from the item list, and with another app in front | The item opened every time and Orca came to the front |
| Focus after the link | On the item pane when it was closed before or already had the focus; otherwise in the chat composer |
| Bot key with an item pane open and the cursor in a text field, twice (provider code without the keypad) | The focus went to the pane of the item just opened both times; for the one with choices the check then gave two options. The field kept its text. A different number on the same screen was not confirmed |
| Focus moved away by accessibility while a Hangul syllable was open, three times, in an own test chat | "한글" and "한글한글" unchanged after coming back, "한글한글하" unchanged while away |
| Bot key pressed three times for a bot with two waiting items, from another app | Older question, newer question, home; after visiting other bots it started at the older one again |

Provider code without the keypad: the built `OrcaControl` ran in a harness that called its key handler.

| Tested | Result |
|---|---|
| Key 1; Down four times and Up once | Opened the first bot's home, the second bot's home, its workspace (Hangul in the path), the third bot's home, back and forth again; every step was the active workspace seconds later |
| Hold 4, key 1, tap 4, hold 4 | Pinned a bot's home, came back to it, cleared |
| 2, 1, 3 within 0.6 s | Ended on 3 |
| Colours computed | Finished, working and idle were seen; waiting and failed only in unit tests |
| Cost | 5.8 s of CPU in 62 s of polling, about 9% of one core |

Not run in the harness: phrase insertion, Tab, Left/Right and the pause while locked. The key events behind the first three are the ones tested above.
