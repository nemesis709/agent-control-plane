-- Tartarus keys -> Paseo, Paseo state -> Tartarus RGB.
--
-- Load after tartarus_probe from ~/.hammerspoon/init.lua:
--   agentControl = require("agent_control")
--   agentControl.start(tartarusProbe, {
--     projects = { { name = "agent-control-plane", cwd = "/path/to/repo" } },
--     leads = { { button = "1", key = 1, hq = "secretary", name = "비서 대장" } },
--   })
--
-- Paseo stays the runtime: this module only sends prompts through the paseo CLI
-- and polls agent state. Approvals happen in Paseo's own UI.
--
-- Keys 1-5 are session slots. A slot opens its pinned session, or for a lead
-- button the HQ lead labelled role=lead and hq=<name>. The new-task key creates
-- a standalone task labelled acp=task (paseo run).

local M = {}

-- The paseo CLI: the link the Paseo app installs, else the copy inside the app.
local function defaultPaseoPath()
  local candidates = {
    os.getenv("HOME") .. "/.local/bin/paseo",
    "/Applications/Paseo.app/Contents/Resources/bin/paseo",
  }
  for _, path in ipairs(candidates) do
    if hs.fs.attributes(path) then return path end
  end
  return candidates[1]
end

M.config = {
  paseoPath = defaultPaseoPath(),
  host = nil, -- Paseo daemon endpoint or pairing URL; nil uses this Mac
  bridgeScript = nil, -- gateway/src/bridge.ts; set by init.lua when the SDK is installed
  nodePath = (function()
    for _, path in ipairs({ "/opt/homebrew/bin/node", "/usr/local/bin/node" }) do
      if hs.fs.attributes(path) then return path end
    end
  end)(),
  taskLabel = { key = "acp", value = "task" },
  provider = "claude",
  mode = "plan",
  projects = {},
  leads = {},
  newTaskButton = nil, -- the standalone-task key was unused; key 7 is undo now
  newTaskKey = nil,
  inboxButton = nil, -- Mode stays free for layer switching
  -- Session slots on keys 1-5. Hold a key for holdSeconds to pin the session
  -- on screen (or unpin it); tap to open the pinned session, and tap again to
  -- step through its descendants that wait for a decision. A slot whose button
  -- matches a lead falls back to that lead when nothing is pinned.
  slots = {
    { button = "1", key = 1 }, { button = "2", key = 2 }, { button = "3", key = 3 },
    { button = "4", key = 4 }, { button = "5", key = 5 },
  },
  holdSeconds = 1,
  pollSeconds = 3,
  serverId = nil, -- Paseo server id for deep links (paseo://h/<server>/agent/<id>)
  -- Keys 11-14 are a scale of agreement: 11 no (0), 12 unsure (0.5),
  -- 13 yes (1), 14 no basis to judge (NaN).
  -- Quick replies typed into the Paseo session on screen: button -> text.
  quickReplies = {
    ["12"] = "판단이 안 서. 선택지와 장단점을 비교해서 다시 제안해",
    ["14"] = "판단할 근거가 없어. 확인해서 근거와 함께 짧게 보고해",
  },
  -- Decision keys: answer a pending permission of the session on screen, or
  -- send the text when there is none.
  decisions = {
    ["11"] = { permit = "deny", text = "반대. 그 방법은 하지 말고 멈춰" },
    ["13"] = { permit = "allow", text = "동의. 그대로 진행해" },
  },
}

local probe = nil
local pollTimer = nil
local workspaceTimer = nil
local polling = false
local lastKeyStates = {}
local pendingAgentId = nil -- first agent with a pending permission, refreshed by poll
local pendingRequests = {} -- latest paseo permit ls --json, refreshed by poll
local lastAgents = {} -- latest paseo ls -g --json, refreshed by poll
local slotTarget = {} -- button -> agent id the slot opens, refreshed by poll
local slotPending = {} -- button -> descendant agent ids waiting for a decision
local visibleSession -- defined with the quick replies below
local SLOT_SETTINGS = "agentControlPlane.slots"
local pins = hs.settings.get(SLOT_SETTINGS) or {} -- button -> agent id, or EMPTY
local EMPTY = "none" -- a slot the user cleared: no pin and no lead fallback
local blinking = {} -- key -> true while a blink runs
local sessionOrder = {} -- agent ids for Paseo session cycling, refreshed by poll
local currentSession = nil -- last agent opened from here
local firstSeen = {} -- agent id -> first-seen counter, keeps session order stable
local seenCounter = 0
local function nextSeen() seenCounter = seenCounter + 1; return seenCounter end
local workspaceRank = {} -- workspace id -> position in paseo workspace ls
-- Workspaces confirmed gone from paseo workspace ls (archived). Agents in them
-- can still be listed, and even wait on a permission, but are no longer shown
-- in Paseo's sidebar, so the keypad ignores them.
local archivedWorkspaces = {}
local lastWorkspaceRefresh = 0

local function log(message)
  if probe and probe.logPath then
    local file = io.open(probe.logPath, "a")
    if file then
      file:write(os.date("%Y-%m-%dT%H:%M:%S") .. " agent " .. message .. "\n")
      file:close()
    end
  end
end

-- Environment for the paseo CLI. Only these variables are passed, so PASEO_*
-- variables inherited from whatever launched Hammerspoon (for example an agent
-- terminal) cannot make the keypad act as that agent. Messages then come from
-- the person, and new tasks have no parent agent.
local function cliEnvironment()
  local env = {}
  for _, name in ipairs({ "HOME", "USER", "LOGNAME", "PATH", "SHELL", "TMPDIR", "LANG", "LC_ALL" }) do
    env[name] = os.getenv(name)
  end
  env.PATH = env.PATH or "/usr/bin:/bin:/usr/sbin:/sbin"
  return env
end

-- Runs the paseo CLI asynchronously and passes stdout to onDone(ok, stdout).
local function paseo(args, onDone)
  if M.config.host then
    args = { table.unpack(args) }
    table.insert(args, "--host")
    table.insert(args, M.config.host)
  end
  local task = hs.task.new(M.config.paseoPath, function(exitCode, stdout, stderr)
    if exitCode ~= 0 then
      log("paseo " .. args[1] .. " exit=" .. tostring(exitCode) .. " " .. tostring(stderr):sub(1, 200))
    end
    if onDone then onDone(exitCode == 0, stdout) end
  end, args)
  if task then task:setEnvironment(cliEnvironment()) end
  if not task or not task:start() then
    log("error could not start paseo")
    if onDone then onDone(false, nil) end
  end
end

-- Frees a slot pin once paseo inspect confirms its session is archived or
-- deleted. Any other failure (daemon down, timeout) keeps the pin.
local pinChecks = {} -- agent id -> true while an inspect runs
local function confirmPinGone(button, agentId)
  if pinChecks[agentId] then return end
  pinChecks[agentId] = true
  paseo({ "inspect", agentId, "--json" }, function(ok, stdout)
    pinChecks[agentId] = nil
    local gone = false
    if ok then
      local decoded, info = pcall(hs.json.decode, stdout or "")
      gone = decoded and type(info) == "table" and (info.Archived == true or info.ArchivedAt ~= nil)
    else
      gone = tostring(stdout):find("AGENT_NOT_FOUND", 1, true) ~= nil
    end
    if gone and pins[button] == agentId then
      pins[button] = nil
      hs.settings.set(SLOT_SETTINGS, pins)
      slotTarget[button] = nil
      log("slot=" .. button .. " freed")
    end
  end)
end

-- Small notice at the bottom of the screen, used only when something needs
-- attention (a failure or a key that cannot act). Success shows no notice.
local noticeStyle = {
  textSize = 14,
  radius = 8,
  atScreenEdge = 2,
  fadeInDuration = 0.1,
  fadeOutDuration = 0.2,
  strokeColor = { white = 0, alpha = 0 },
  fillColor = { white = 0.1, alpha = 0.85 },
}

local function notice(message)
  hs.alert.show(message, noticeStyle, 1.5)
end

local function refreshWorkspaceRank()
  paseo({ "workspace", "ls", "--json" }, function(ok, stdout)
    if not ok then return end
    local decoded, list = pcall(hs.json.decode, stdout or "")
    if not decoded or type(list) ~= "table" then return end
    workspaceRank = {}
    for i, ws in ipairs(list) do
      if ws.workspaceId then workspaceRank[ws.workspaceId] = i end
    end
    archivedWorkspaces = {}
    for _, agent in ipairs(lastAgents) do
      local ws = agent.workspaceId
      if ws and not workspaceRank[ws] then archivedWorkspaces[ws] = true end
    end
  end)
end

-- An agent the keypad shows: not closed and not in an archived workspace. An
-- agent in a workspace not seen yet counts as shown and triggers a refresh, so
-- a newly created workspace appears at once.
local function isShown(agent)
  if agent.status == "closed" then return false end
  local ws = agent.workspaceId
  if not ws then return true end
  if archivedWorkspaces[ws] then return false end
  if not workspaceRank[ws] and hs.timer.secondsSinceEpoch() - lastWorkspaceRefresh > 5 then
    lastWorkspaceRefresh = hs.timer.secondsSinceEpoch()
    refreshWorkspaceRank()
  end
  return true
end

local function oneLine(text, limit)
  local line = text:gsub("%s+", " ")
  return line:sub(1, limit)
end

-- Sending -------------------------------------------------------------------

local function createTask(project, prompt)
  local label = M.config.taskLabel.key .. "=" .. M.config.taskLabel.value
  local args = {
    "run", "--no-wait", "-q",
    "--title", oneLine(prompt, 60),
    "--label", label,
    "--provider", M.config.provider,
    "--mode", M.config.mode,
    "--cwd", project.cwd,
    prompt,
  }
  paseo(args, function(ok)
    if not ok then notice("작업을 만들지 못했어") end
    if ok then M.poll() end
  end)
end

-- Prompt window ---------------------------------------------------------------

local chooser = nil
local currentTarget = nil -- { kind = "project", item = project }

local function choicesFor(query)
  local target = currentTarget
  local name = target.item.name
  local hint = "새 작업 만들기"
  return { {
    text = (query ~= "" and ("보내기: " .. query)) or ("(비어 있음) → " .. name),
    subText = name .. " · " .. hint,
  } }
end

local function openPrompt(target)
  currentTarget = target
  if not chooser then
    chooser = hs.chooser.new(function(choice)
      if not choice or not currentTarget then return end
      local prompt = chooser:query() or ""
      if prompt:match("^%s*$") then
        notice("보낼 내용이 없어")
        return
      end
      createTask(currentTarget.item, prompt)
    end)
    chooser:queryChangedCallback(function(query)
      chooser:choices(choicesFor(query))
    end)
  end
  chooser:placeholderText(target.item.name .. " (엄지로 말하기, 검지로 보내기, 약지로 취소)")
  chooser:query("")
  chooser:choices(choicesFor(""))
  chooser:show()
end

function M.newTask()
  local project = M.config.projects[1]
  if not project then
    notice("projects 설정이 비어 있어")
    return
  end
  openPrompt({ kind = "project", item = project })
end

-- Opens the agent in the Paseo app. The link format comes from Paseo's own
-- buildAgentDeepLink: paseo://h/<serverId>/agent/<agentId>.
function M.openAgent(agentId)
  if not M.config.serverId then
    notice("serverId 설정이 비어 있어")
    return
  end
  hs.urlevent.openURL("paseo://h/" .. hs.http.encodeForQuery(M.config.serverId)
    .. "/agent/" .. hs.http.encodeForQuery(agentId))
end

-- Current session cycling order (agent ids), for inspection.
function M.sessionOrder()
  return sessionOrder
end

-- Moves to the previous (-1) or next (+1) open session in the workspace of the
-- session on screen.
function M.cycleInWorkspace(delta)
  local onScreen = visibleSession and visibleSession() or currentSession
  if not onScreen then
    notice("어느 세션인지 모르겠어. Paseo에서 세션을 열어줘")
    return
  end
  local workspaceId = nil
  for _, agent in ipairs(lastAgents) do
    if agent.id == onScreen then workspaceId = agent.workspaceId end
  end
  local siblings = {}
  for _, agent in ipairs(lastAgents) do
    if agent.workspaceId == workspaceId and agent.status ~= "closed" then
      table.insert(siblings, agent)
    end
  end
  if #siblings < 2 then return end
  -- Stable order: the order this module first saw each session, so activity
  -- does not reshuffle it.
  for _, agent in ipairs(siblings) do
    firstSeen[agent.id] = firstSeen[agent.id] or nextSeen()
  end
  table.sort(siblings, function(a, b) return firstSeen[a.id] < firstSeen[b.id] end)
  local index = 1
  for i, agent in ipairs(siblings) do
    if agent.id == onScreen then index = i end
  end
  index = ((index - 1 + delta) % #siblings) + 1
  currentSession = siblings[index].id
  M.openAgent(currentSession)
end

-- Moves to the previous (-1) or next (+1) open Paseo session.
function M.cycleSession(delta)
  if #sessionOrder == 0 then return end
  local index = 0
  for i, id in ipairs(sessionOrder) do
    if id == currentSession then index = i end
  end
  index = ((index - 1 + delta) % #sessionOrder) + 1
  currentSession = sessionOrder[index]
  M.openAgent(currentSession)
end

-- Opens a slot's session. Pressed again while that session (or one of its
-- waiting descendants) is on screen, it steps to the next descendant that waits
-- for a decision and finally back to the session itself.
function M.openSlot(button)
  local target = slotTarget[button]
  if not target then
    notice("이 키에는 세션이 없어. 세션을 열고 길게 눌러 꽂아줘")
    return
  end
  local pending = slotPending[button] or {}
  local onScreen = visibleSession and visibleSession() or nil
  local nextId = target
  if #pending > 0 and onScreen then
    if onScreen == target then
      nextId = pending[1]
    else
      for i, id in ipairs(pending) do
        if id == onScreen then
          nextId = pending[i + 1] or target
          break
        end
      end
    end
  end
  currentSession = nextId
  M.openAgent(nextId)
end

-- Slot targets and waiting descendants, for inspection from hs -c.
function M.slotState()
  return { targets = slotTarget, pending = slotPending }
end

-- Kept for the thumbstick: opens the slot of a configured lead.
function M.talkToLead(lead)
  if lead then M.openSlot(lead.button) end
end

-- State polling -------------------------------------------------------------

local function decodeList(stdout)
  local ok, value = pcall(hs.json.decode, stdout or "")
  if ok and type(value) == "table" then return value end
  return nil
end

local function hasLabel(agent, key, value)
  return type(agent.labels) == "table" and agent.labels[key] == value
end

-- paseo permit ls --json returns [{ id, agentId, agentShortId, name, description }].
local function waitsForPermission(agentId, permissions)
  for _, request in ipairs(permissions or {}) do
    if request.agentId == agentId then return true end
  end
  return false
end

-- decision: a permission request is pending; running: working;
-- done: idle with a reply waiting; idle: nothing to show.
local function stateOf(agents, permissions)
  local anyIdle = false
  for _, agent in ipairs(agents) do
    if waitsForPermission(agent.id, permissions) then return "decision" end
  end
  for _, agent in ipairs(agents) do
    if agent.status == "running" then return "running" end
    if agent.status == "idle" then anyIdle = true end
  end
  return anyIdle and "done" or "idle"
end

-- Colour changes from one applyState are collected here and sent in a single
-- backlight call by flushRender: every call leaks USB connections (see
-- tartarus_probe.lua), so fewer calls keep the keypad running longer.
local pendingColors = nil

local function render(key, state)
  if blinking[key] then return end
  if lastKeyStates[key] == state then return end
  lastKeyStates[key] = state
  pendingColors = pendingColors or {}
  pendingColors[key] = probe.statusColors[state]
  log("key=" .. key .. " state=" .. state)
end

local function flushRender()
  if not pendingColors then return end
  local changes = pendingColors
  pendingColors = nil
  probe.setKeyColors(changes)
end

-- Applies one view of Paseo state (agents and pending permissions) to the
-- keys. Fed by the SDK bridge when it runs, otherwise by CLI polling.
local function applyState(agents, permissions)
  pendingAgentId = permissions[1] and permissions[1].agentId or nil
  pendingRequests = permissions
  lastAgents = agents

  -- Session order: leads first (config order), then the other open agents
  -- grouped by workspace. Within a workspace an agent keeps the position it
  -- had when first seen, so activity does not reshuffle the list.
  local order, seen = {}, {}
  for _, lead in ipairs(M.config.leads) do
    for _, agent in ipairs(agents) do
      if hasLabel(agent, "role", "lead") and hasLabel(agent, "hq", lead.hq)
        and isShown(agent) and not seen[agent.id] then
        table.insert(order, agent.id); seen[agent.id] = true
      end
    end
  end
  local workspaces, byWorkspace = {}, {}
  for _, agent in ipairs(agents) do
    if isShown(agent) and not seen[agent.id] then
      firstSeen[agent.id] = firstSeen[agent.id] or nextSeen()
      local ws = agent.workspaceId or ""
      if not byWorkspace[ws] then
        byWorkspace[ws] = {}
        table.insert(workspaces, ws)
      end
      table.insert(byWorkspace[ws], agent.id)
    end
  end
  table.sort(workspaces, function(a, b)
    return (workspaceRank[a] or math.huge) < (workspaceRank[b] or math.huge)
      or ((workspaceRank[a] or math.huge) == (workspaceRank[b] or math.huge) and a < b)
  end)
  for _, ws in ipairs(workspaces) do
    table.sort(byWorkspace[ws], function(a, b) return firstSeen[a] < firstSeen[b] end)
    for _, id in ipairs(byWorkspace[ws]) do table.insert(order, id) end
  end
  sessionOrder = order

  local tasks = {}
  for _, agent in ipairs(agents) do
    if hasLabel(agent, M.config.taskLabel.key, M.config.taskLabel.value) then
      table.insert(tasks, agent)
    end
  end
  if M.config.newTaskKey then render(M.config.newTaskKey, stateOf(tasks, permissions)) end

  -- Slots: each colours by its session plus every descendant, found
  -- through the paseo.parent-agent-id label. Lead fallbacks also include
  -- agents carrying the lead's hq label.
  local byId, children, listed = {}, {}, {}
  for _, agent in ipairs(agents) do
    listed[agent.id] = true
    if isShown(agent) then
      byId[agent.id] = agent
      local parent = type(agent.labels) == "table" and agent.labels["paseo.parent-agent-id"]
      if parent then
        children[parent] = children[parent] or {}
        table.insert(children[parent], agent)
      end
    end
  end
  local leadByButton = {}
  for _, lead in ipairs(M.config.leads) do leadByButton[lead.button] = lead end

  for _, slot in ipairs(M.config.slots) do
    local id = pins[slot.button]
    local cleared = id == EMPTY
    if cleared then id = nil end
    -- A pinned session missing from one list is not proof it is gone: right
    -- after a restart the list can be incomplete (2026-12-04 slot 3 lost a
    -- running session). Ask paseo inspect and free the pin only when the
    -- session is archived or not found. A closed session keeps its pin.
    if id and not listed[id] then confirmPinGone(slot.button, id) end
    local lead = leadByButton[slot.button]
    if not id and lead and not cleared then
      for _, agent in ipairs(agents) do
        if hasLabel(agent, "role", "lead") and hasLabel(agent, "hq", lead.hq)
          and byId[agent.id] then
          id = agent.id
          break
        end
      end
    end
    slotTarget[slot.button] = id

    local family, inFamily = {}, {}
    local function add(agent)
      if agent and not inFamily[agent.id] then
        inFamily[agent.id] = true
        table.insert(family, agent)
        for _, child in ipairs(children[agent.id] or {}) do add(child) end
      end
    end
    if id then add(byId[id]) end
    if id and lead and pins[slot.button] == nil then
      for _, agent in ipairs(agents) do
        if byId[agent.id] and hasLabel(agent, "hq", lead.hq) then add(agent) end
      end
    end
    slotPending[slot.button] = {}
    for _, agent in ipairs(family) do
      if agent.id ~= id and waitsForPermission(agent.id, permissions) then
        table.insert(slotPending[slot.button], agent.id)
      end
    end
    if id and waitsForPermission(id, permissions) then
      table.insert(slotPending[slot.button], 1, id)
    end
    render(slot.key, #family > 0 and stateOf(family, permissions) or "idle")
  end
  flushRender()
end

-- Paseo SDK bridge ------------------------------------------------------------
-- A long-running Node process (gateway/src/bridge.ts) holds an SDK connection,
-- pushes agent state as JSON lines and takes commands on stdin. While it is
-- live the keypad skips CLI polling; when it is missing or dies, the CLI
-- fallback below keeps every key working.

local bridge = { task = nil, buffer = "", connected = false, lastAgentsAt = 0, nextId = 0, callbacks = {}, restarts = 0 }

local function now() return hs.timer.secondsSinceEpoch() end

-- The bridge republishes at least every 30 s, so older state means it stalled.
local function bridgeLive()
  return bridge.task ~= nil and bridge.connected and (now() - bridge.lastAgentsAt) < 75
end

local function onBridgeLine(line)
  local ok, message = pcall(hs.json.decode, line)
  if not ok or type(message) ~= "table" then return end
  if message.type == "status" then
    bridge.connected = message.connected == true
    if not bridge.connected then log("bridge disconnected: " .. tostring(message.error)) end
  elseif message.type == "agents" and type(message.agents) == "table" then
    bridge.connected = true
    bridge.lastAgentsAt = now()
    bridge.restarts = 0
    local permissions = {}
    for _, agent in ipairs(message.agents) do
      for _, request in ipairs(agent.pendingPermissions or {}) do
        table.insert(permissions, { id = request.id, agentId = agent.id, description = request.description })
      end
    end
    applyState(message.agents, permissions)
  elseif message.type == "result" then
    local callback = bridge.callbacks[message.id]
    bridge.callbacks[message.id] = nil
    if callback then callback(message.ok == true, message.error) end
  end
end

local startBridge

local function onBridgeExit(exitCode)
  log("bridge exited code=" .. tostring(exitCode))
  bridge.task, bridge.connected, bridge.buffer = nil, false, ""
  for id, callback in pairs(bridge.callbacks) do
    bridge.callbacks[id] = nil
    callback(false, "bridge exited")
  end
  if bridge.restarts < 5 then
    bridge.restarts = bridge.restarts + 1
    hs.timer.doAfter(10 * bridge.restarts, function() startBridge() end)
  end
end

startBridge = function()
  local script, node = M.config.bridgeScript, M.config.nodePath
  -- Remote daemons use the CLI's pairing link; the SDK bridge is local only.
  if bridge.task or not script or not node or M.config.host then return end
  local task = hs.task.new(node, onBridgeExit, function(_, stdout, stderr)
    if stdout and stdout ~= "" then
      bridge.buffer = bridge.buffer .. stdout
      while true do
        local index = bridge.buffer:find("\n", 1, true)
        if not index then break end
        local line = bridge.buffer:sub(1, index - 1)
        bridge.buffer = bridge.buffer:sub(index + 1)
        if line ~= "" then onBridgeLine(line) end
      end
    end
    if stderr and stderr ~= "" then log("bridge stderr " .. stderr:sub(1, 200)) end
    return true
  end, { "--experimental-strip-types", "--no-warnings", script })
  if not task then return end
  task:setEnvironment(cliEnvironment())
  task:setWorkingDirectory(script:match("^(.*)/src/[^/]+$") or "/")
  if task:start() then
    bridge.task = task
    log("bridge started")
  end
end

-- Sends one command to the bridge; onDone(ok, error) runs on its result.
local function bridgeCommand(command, onDone)
  bridge.nextId = bridge.nextId + 1
  local id = "k" .. bridge.nextId
  command.id = id
  bridge.callbacks[id] = onDone
  bridge.task:setInput(hs.json.encode(command) .. "\n")
  hs.timer.doAfter(10, function()
    local callback = bridge.callbacks[id]
    if callback then
      bridge.callbacks[id] = nil
      callback(false, "timeout")
    end
  end)
end

function M.bridgeState()
  return { running = bridge.task ~= nil, live = bridgeLive(), restarts = bridge.restarts }
end

function M.poll()
  if bridgeLive() then return end
  if polling then return end
  polling = true
  paseo({ "ls", "-g", "--json" }, function(okAgents, agentsOut)
    paseo({ "permit", "ls", "--json" }, function(okPermits, permitsOut)
      polling = false
      local agents = okAgents and decodeList(agentsOut) or nil
      if agents == nil then return end
      local permissions = okPermits and decodeList(permitsOut) or {}
      applyState(agents, permissions)
    end)
  end)
end

-- Quick replies ---------------------------------------------------------------

local function paseoIsFront()
  local app = hs.application.frontmostApplication()
  return app and app:name() == "Paseo"
end

-- The Paseo window title is the name of the session on screen. Returns that
-- session's agent id; a name shared by several open agents is resolved below.
visibleSession = function()
  if not paseoIsFront() then return nil end
  local app = hs.application.get("Paseo")
  local window = app and app:focusedWindow()
  local title = window and window:title()
  if not title or title == "" then return nil end
  local matches = {}
  for _, agent in ipairs(lastAgents) do
    if agent.name == title and agent.status ~= "closed" then table.insert(matches, agent) end
  end
  if #matches == 1 then return matches[1].id end
  -- Same name twice (for example a lead and its successor): prefer the session
  -- last opened from the keypad, then the HQ lead; otherwise refuse to guess.
  for _, agent in ipairs(matches) do
    if agent.id == currentSession then return agent.id end
  end
  local leads = {}
  for _, agent in ipairs(matches) do
    if type(agent.labels) == "table" and agent.labels.role == "lead" then table.insert(leads, agent) end
  end
  if #leads == 1 then return leads[1].id end
  return nil
end

-- Sends the text to the session on screen through the CLI, so whatever is in
-- the input box is never mixed in. A person can only interrupt or steer; steer joins a running turn without cancelling it.
function M.quickReply(text)
  local agentId = visibleSession()
  if not agentId then
    notice("어느 세션인지 모르겠어. Paseo에서 세션을 열어줘")
    return
  end
  local function done(ok)
    if not ok then notice("보내지 못했어") end
    log("quick reply ok=" .. tostring(ok))
    if ok then M.poll() end
  end
  if bridgeLive() then
    bridgeCommand({ cmd = "send", agentId = agentId, text = text }, done)
  else
    paseo({ "send", "--no-wait", "--behavior", "steer", agentId, text }, done)
  end
end

-- Answers the pending permission of the session on screen; otherwise sends
-- the decision as a reply to that session.
function M.decide(decision)
  local agentId = visibleSession()
  if not agentId then
    notice("어느 세션인지 모르겠어. Paseo에서 세션을 열어줘")
    return
  end
  local request = nil
  for _, item in ipairs(pendingRequests) do
    if item.agentId == agentId then
      request = item
      break
    end
  end
  if not request then
    M.quickReply(decision.text)
    return
  end
  local function done(ok)
    local verb = decision.permit == "allow" and "허용" or "거부"
    if not ok then notice(verb .. "하지 못했어") end
    log("permit " .. decision.permit .. " ok=" .. tostring(ok))
    if ok then M.poll() end
  end
  -- Only ids from the current pending list are sent: the daemon also reports
  -- success for unknown request ids.
  if bridgeLive() then
    bridgeCommand({ cmd = "permit", agentId = request.agentId, requestId = request.id, allow = decision.permit == "allow" }, done)
  else
    paseo({ "permit", decision.permit, request.agentId, request.id }, done)
  end
end

-- Wildcard slots --------------------------------------------------------------

-- One flash (two backlight calls) instead of a blinking sequence: each call
-- leaks USB connections (see tartarus_probe.lua).
local function blink(key, color)
  blinking[key] = true
  probe.setKeyColor(key, color)
  hs.timer.doAfter(0.6, function()
    blinking[key] = nil
    lastKeyStates[key] = nil
    M.poll()
  end)
end

-- Hold on a slot:
--   empty slot, session on screen        -> pin it (white blink)
--   slot's own session on screen         -> clear the slot (red blink, then off)
--   another session on screen            -> refuse, keep the pin (red blink)
--   outside Paseo                        -> clear the slot (red blink, then off)
-- A cleared slot stays empty, without the lead fallback, until pinned again.
local function holdSlot(slot)
  local agentId = visibleSession()
  local target = slotTarget[slot.button]
  local red = { red = 1, green = 0, blue = 0, alpha = 1 }
  if agentId and not target then
    pins[slot.button] = agentId
    hs.settings.set(SLOT_SETTINGS, pins)
    slotTarget[slot.button] = agentId
    log("slot=" .. slot.button .. " pinned")
    blink(slot.key, { red = 1, green = 1, blue = 1, alpha = 1 })
  elseif agentId and agentId ~= target then
    log("slot=" .. slot.button .. " occupied, pin refused")
    blink(slot.key, red)
  elseif target then
    pins[slot.button] = EMPTY
    hs.settings.set(SLOT_SETTINGS, pins)
    slotTarget[slot.button] = nil
    log("slot=" .. slot.button .. " cleared")
    blink(slot.key, red)
  else
    notice("꽂을 세션을 Paseo에서 먼저 열어줘")
  end
end

local function tapSlot(slot)
  M.openSlot(slot.button)
end

-- Tap or hold handling for one key: hold fires once holdSeconds pass while the
-- key is still down; release before that is a tap.
local function tapOrHold(onTap, onHold)
  local timer, held = nil, false
  return function(action)
    if action == "pressed" then
      held = false
      if timer then timer:stop() end
      timer = hs.timer.doAfter(M.config.holdSeconds, function()
        held = true
        onHold()
      end)
    elseif action == "released" then
      if timer then timer:stop(); timer = nil end
      if not held then onTap() end
    end
  end
end

-- Inbox ---------------------------------------------------------------------

-- Jumps to the agent waiting for a decision, or brings Paseo forward.
function M.openInbox()
  if pendingAgentId then
    currentSession = pendingAgentId
    M.openAgent(pendingAgentId)
  else
    hs.application.launchOrFocus("Paseo")
  end
end

function M.start(tartarusProbe, options)
  probe = tartarusProbe
  for key, value in pairs(options or {}) do M.config[key] = value end

  if M.config.newTaskButton then
    probe.buttonHandlers[M.config.newTaskButton] = function(action)
      if action == "pressed" then M.newTask() end
    end
  end
  if M.config.inboxButton then
    probe.buttonHandlers[M.config.inboxButton] = function(action)
      if action == "pressed" then M.openInbox() end
    end
  end
  for button, decision in pairs(M.config.decisions) do
    probe.buttonHandlers[button] = function(action)
      if action == "pressed" then M.decide(decision) end
    end
  end
  for button, text in pairs(M.config.quickReplies) do
    probe.buttonHandlers[button] = function(action)
      if action == "pressed" then M.quickReply(text) end
    end
  end
  for _, slot in ipairs(M.config.slots) do
    probe.buttonHandlers[slot.button] = tapOrHold(
      function() tapSlot(slot) end,
      function() holdSlot(slot) end
    )
  end
  local previousShutdown = hs.shutdownCallback
  hs.shutdownCallback = function()
    if bridge.task then bridge.task:terminate() end
    if previousShutdown then previousShutdown() end
  end
  startBridge()

  if pollTimer then pollTimer:stop() end
  pollTimer = hs.timer.doEvery(M.config.pollSeconds, M.poll)
  lastKeyStates = {}
  refreshWorkspaceRank()
  if workspaceTimer then workspaceTimer:stop() end
  workspaceTimer = hs.timer.doEvery(60, refreshWorkspaceRank)
  M.poll()
  log("started projects=" .. #M.config.projects .. " leads=" .. #M.config.leads)
end

return M
