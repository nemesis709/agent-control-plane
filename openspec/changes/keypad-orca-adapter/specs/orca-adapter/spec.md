# Orca runtime adapter

## ADDED Requirements

### Requirement: Single selected runtime provider
The keypad SHALL use exactly one configured runtime provider, paseo or orca, and SHALL use paseo when none is configured.

#### Scenario: Provider switch
- **WHEN** the configuration changes from orca to paseo and the keypad restarts
- **THEN** keys and pins behave as before this change and no Orca command is issued

### Requirement: Bot slots
On Orca, keys 1, 2 and 3 SHALL be bound to configured bot ids. A tap SHALL open the bot's item that waits for the person, or its Home Chat when no item waits. The view SHALL change only on a key press.

#### Scenario: Open a bot
- **WHEN** key 1 is tapped while another view is on screen and no item of that bot waits for the person
- **THEN** the Home Chat of the bot configured for key 1 opens and Orca comes to the front

#### Scenario: Item waits for an answer
- **WHEN** the key is tapped while items of that bot wait for the person and are not snoozed
- **THEN** the item whose question has waited longest opens, also when another item is on screen

#### Scenario: Several items wait
- **WHEN** the key is tapped repeatedly
- **THEN** the waiting items open one after another, longest wait first, then the bot's workspaces where an agent waits, then the Home Chat, and then the first item again

#### Scenario: New question arrives
- **WHEN** a bot asks a new question and no key is pressed
- **THEN** the view stays as it is

#### Scenario: Step to a waiting workspace
- **WHEN** the key is tapped again while that bot's home is on screen, no item is left in this round and agents in its workspaces wait for a person
- **THEN** the workspace whose agent has waited longest opens

#### Scenario: Bot renamed
- **WHEN** a bot is renamed in Orca
- **THEN** its key still targets the same bot

#### Scenario: Korean bot name or workspace path
- **WHEN** a key targets a bot or workspace whose name or path contains Hangul
- **THEN** it opens like any other

#### Scenario: Orca not running
- **WHEN** a slot is tapped while Orca is not running
- **THEN** Orca is launched and nothing else is sent

### Requirement: Pinned workspaces
On Orca, holding key 4 or 5 SHALL pin the workspace on screen or clear the existing pin, and tapping it SHALL open the pinned workspace.

#### Scenario: Pinned workspace removed
- **WHEN** the pinned workspace no longer exists
- **THEN** the key shows the unavailable colour and a tap opens nothing

### Requirement: Thumbstick navigation
While Orca is in front, the thumbstick SHALL move to the previous or next open chat or tab of the bot or workspace on screen with Left and Right, and to the previous or next workspace that has an agent with Up and Down. It SHALL NOT start a chat by moving.

#### Scenario: Chats of one bot
- **WHEN** a bot's home is on screen with two open chats and Right is pressed
- **THEN** the other chat is shown

#### Scenario: Workspace under a bot
- **WHEN** a bot's home is on screen, the bot has a workspace with an agent and Down is pressed
- **THEN** that workspace opens

#### Scenario: Empty workspace
- **WHEN** Up or Down is pressed and some workspaces have no agent
- **THEN** those workspaces are skipped

#### Scenario: Another app in front
- **WHEN** another app is in front
- **THEN** the thumbstick behaves as it does today for that app

### Requirement: State colours
Keys 1 to 5 SHALL show one state each, the first that applies of: unavailable, waiting for a person, failed and unread, finished and unread, working, nothing to show.

#### Scenario: Worker waits
- **WHEN** any agent in the bot's home or its workspaces is waiting or blocked
- **THEN** the key is yellow

#### Scenario: Open question on an item
- **WHEN** a bot on key 1, 2 or 3 has an item that needs the person and is not snoozed
- **THEN** its key is yellow, also after the chat or item has been read and while the bot or its workers are working

#### Scenario: Question answered
- **WHEN** the person answers the last open question of that bot and no agent waits
- **THEN** the key shows its next state after the next read of the questions

#### Scenario: Questions cannot be read
- **WHEN** reading the questions fails while the rest of the state is current
- **THEN** the key keeps the last known answer

#### Scenario: Bot answered while workers run
- **WHEN** the Home Chat is finished and unread and a worker of that bot is working
- **THEN** the key is green

#### Scenario: Worker finished
- **WHEN** a worker is finished and unread and the Home Chat has been read
- **THEN** the key is not green

#### Scenario: Turn stopped by the person
- **WHEN** the Home Chat's last turn ended by interruption or cancellation
- **THEN** the key is neither green nor red

### Requirement: Honest stale state
The keypad SHALL show the unavailable colour when its last successful read is older than 20 seconds, and SHALL NOT show old state as current.

#### Scenario: Orca quits
- **WHEN** Orca stops answering for more than 20 seconds
- **THEN** keys 1 to 5 turn white, and return to real state after the next successful read

#### Scenario: Keypad reconnected
- **WHEN** the keypad is attached again, or the Mac wakes or is unlocked
- **THEN** the current colours are sent again

### Requirement: Typing only into the field in front
On Orca, keys 6 and 11 to 14 SHALL type only while Orca is the front app and a chat composer has keyboard focus, and otherwise SHALL type nothing and say so.

#### Scenario: Phrase inserted
- **WHEN** key 13 is pressed with a chat composer focused
- **THEN** its configured phrase is inserted once at the cursor, any draft is kept and nothing is submitted

#### Scenario: Another app in front
- **WHEN** key 6, 11, 12, 13 or 14 is pressed while another app is in front
- **THEN** nothing is typed

#### Scenario: Other field focused
- **WHEN** the focused element is a terminal, an editor, a search field or cannot be read
- **THEN** nothing is typed

#### Scenario: Syllable still being composed
- **WHEN** a phrase key is pressed while the last Korean syllable is unfinished
- **THEN** the syllable is kept and the phrase follows it once

#### Scenario: No suggestion to accept
- **WHEN** key 6 is pressed and the composer shows no suggestion
- **THEN** the composer keeps the keyboard focus and its text

### Requirement: Answering the question on screen
On Orca, holding Mode and pressing 1, 2, 3 or 4 SHALL choose that option of the question on screen. It SHALL do so only while Orca is the front app, exactly one question is visible, the focus is in the pane of that question and not in an editable field, and the question has that many options. Otherwise it SHALL type nothing and say so.

#### Scenario: Option chosen
- **WHEN** a question with three options takes number keys and Mode with 2 is pressed
- **THEN** its second option is chosen

#### Scenario: Number above the options
- **WHEN** the question has two options and Mode with 3 is pressed
- **THEN** nothing is typed

#### Scenario: Cursor in a field
- **WHEN** the cursor is in the composer or in the field for another answer
- **THEN** nothing is typed

#### Scenario: Question not certain
- **WHEN** no question or more than one is found on screen, or the focus is elsewhere
- **THEN** nothing is typed

#### Scenario: Mode released first
- **WHEN** Mode is released before the number key
- **THEN** releasing the number key opens and pins nothing

#### Scenario: Without Mode
- **WHEN** 1, 2, 3 or 4 is pressed without Mode while a question is on screen
- **THEN** the key moves the view as usual and answers nothing

### Requirement: Focus on the item just opened
When a bot key has opened an item on Orca, the keypad SHALL move the keyboard focus to that item's pane, so that Mode with 1 to 4 can answer it. It SHALL do so only after confirming that the item on screen has the number just opened, and SHALL NOT move the focus for any other reason than a bot key opening an item.

#### Scenario: Cursor was in the composer
- **WHEN** a bot key opens an item while another item is open and the cursor is in the chat composer
- **THEN** the focus moves to the item's pane and the composer keeps its text

#### Scenario: Number not confirmed
- **WHEN** the item on screen has another number, or its number cannot be read
- **THEN** the focus stays where it is

#### Scenario: Person types meanwhile
- **WHEN** the person types on a keyboard while the item is being opened
- **THEN** the focus stays where it is

#### Scenario: New question without a key press
- **WHEN** polling finds a new waiting item
- **THEN** neither the view nor the focus changes

### Requirement: No other answers
Apart from Mode with 1 to 4, the keypad SHALL NOT answer questions or permission prompts or submit messages on Orca through its slot, decision or phrase keys.

#### Scenario: Agent waiting in the background
- **WHEN** an agent that is not on screen waits for permission and key 11 or 13 is pressed
- **THEN** that agent receives nothing

### Requirement: No private content in logs
The keypad SHALL log only states, ids and counts from Orca.

#### Scenario: Waiting agent with a pending command
- **WHEN** an agent waits with a pending command
- **THEN** the log contains its state but not the command, title or prompt
