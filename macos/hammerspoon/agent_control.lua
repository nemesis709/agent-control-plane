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
-- Leads are HQ lead agents labelled role=lead and hq=<name>. Their key sends a
-- message to the lead (paseo send). The new-task key creates a standalone task
-- labelled acp=task (paseo run).

local M = {}

M.config = {
  paseoPath = os.getenv("HOME") .. "/.local/bin/paseo",
  taskLabel = { key = "acp", value = "task" },
  provider = "claude",
  mode = "plan",
  projects = {},
  leads = {},
  newTaskButton = "7",
  newTaskKey = 7,
  inboxButton = "Mode",
  pollSeconds = 3,
  serverId = nil, -- Paseo server id for deep links (paseo://h/<server>/agent/<id>)
}

local probe = nil
local pollTimer = nil
local workspaceTimer = nil
local polling = false
local lastKeyStates = {}
local leadAgents = {} -- hq -> agent id, refreshed by poll
local pendingAgentId = nil -- first agent with a pending permission, refreshed by poll
local sessionOrder = {} -- agent ids for Paseo session cycling, refreshed by poll
local currentSession = nil -- last agent opened from here
local firstSeen = {} -- agent id -> first-seen counter, keeps session order stable
local seenCounter = 0
local function nextSeen() seenCounter = seenCounter + 1; return seenCounter end
local workspaceRank = {} -- workspace id -> position in paseo workspace ls

local function refreshWorkspaceRank()
  local task = hs.task.new(M.config.paseoPath, function(exitCode, stdout)
    if exitCode ~= 0 then return end
    local ok, list = pcall(hs.json.decode, stdout or "")
    if not ok or type(list) ~= "table" then return end
    workspaceRank = {}
    for i, ws in ipairs(list) do
      if ws.workspaceId then workspaceRank[ws.workspaceId] = i end
    end
  end, { "workspace", "ls", "--json" })
  if task then task:start() end
end

local function log(message)
  if probe and probe.logPath then
    local file = io.open(probe.logPath, "a")
    if file then
      file:write(os.date("%Y-%m-%dT%H:%M:%S") .. " agent " .. message .. "\n")
      file:close()
    end
  end
end

-- Runs the paseo CLI asynchronously and passes stdout to onDone(ok, stdout).
local function paseo(args, onDone)
  local task = hs.task.new(M.config.paseoPath, function(exitCode, stdout, stderr)
    if exitCode ~= 0 then
      log("paseo " .. args[1] .. " exit=" .. tostring(exitCode) .. " " .. tostring(stderr):sub(1, 200))
    end
    if onDone then onDone(exitCode == 0, stdout) end
  end, args)
  if not task or not task:start() then
    log("error could not start paseo")
    if onDone then onDone(false, nil) end
  end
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
    hs.alert.show(ok and ("작업을 보냈어: " .. project.name) or "작업을 만들지 못했어")
    if ok then M.poll() end
  end)
end

local function sendToLead(lead, prompt)
  local agentId = leadAgents[lead.hq]
  if not agentId then
    hs.alert.show(lead.name .. "를 찾지 못했어")
    return
  end
  paseo({ "send", "--no-wait", "--behavior", "queue", agentId, prompt }, function(ok)
    hs.alert.show(ok and (lead.name .. "에게 보냈어") or (lead.name .. "에게 보내지 못했어"))
    if ok then M.poll() end
  end)
end

-- Prompt window ---------------------------------------------------------------

local chooser = nil
local currentTarget = nil -- { kind = "project" | "lead", item = ... }

local function choicesFor(query)
  local target = currentTarget
  local name = target.item.name
  local hint = target.kind == "lead" and "대장에게 보내기" or "새 작업 만들기"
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
        hs.alert.show("보낼 내용이 없어")
        return
      end
      if currentTarget.kind == "lead" then
        sendToLead(currentTarget.item, prompt)
      else
        createTask(currentTarget.item, prompt)
      end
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
    hs.alert.show("projects 설정이 비어 있어")
    return
  end
  openPrompt({ kind = "project", item = project })
end

-- Opens the agent in the Paseo app. The link format comes from Paseo's own
-- buildAgentDeepLink: paseo://h/<serverId>/agent/<agentId>.
function M.openAgent(agentId)
  if not M.config.serverId then
    hs.alert.show("serverId 설정이 비어 있어")
    return
  end
  hs.urlevent.openURL("paseo://h/" .. hs.http.encodeForQuery(M.config.serverId)
    .. "/agent/" .. hs.http.encodeForQuery(agentId))
end

-- Current session cycling order (agent ids), for inspection.
function M.sessionOrder()
  return sessionOrder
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

-- A lead key jumps to that lead's session in Paseo.
function M.talkToLead(lead)
  local agentId = leadAgents[lead.hq]
  if not agentId then
    hs.alert.show(lead.name .. "를 찾지 못했어")
    return
  end
  currentSession = agentId
  M.openAgent(agentId)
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

local function render(key, state)
  if lastKeyStates[key] == state then return end
  lastKeyStates[key] = state
  probe.setKeyColor(key, probe.statusColors[state])
  log("key=" .. key .. " state=" .. state)
end

function M.poll()
  if polling then return end
  polling = true
  paseo({ "ls", "-g", "--json" }, function(okAgents, agentsOut)
    paseo({ "permit", "ls", "--json" }, function(okPermits, permitsOut)
      polling = false
      local agents = okAgents and decodeList(agentsOut) or nil
      if agents == nil then return end
      local permissions = okPermits and decodeList(permitsOut) or {}
      pendingAgentId = permissions[1] and permissions[1].agentId or nil

      -- Session order: leads first (config order), then the other open agents
      -- grouped by workspace. Within a workspace an agent keeps the position it
      -- had when first seen, so activity does not reshuffle the list.
      local order, seen = {}, {}
      for _, lead in ipairs(M.config.leads) do
        for _, agent in ipairs(agents) do
          if hasLabel(agent, "role", "lead") and hasLabel(agent, "hq", lead.hq)
            and agent.status ~= "closed" and not seen[agent.id] then
            table.insert(order, agent.id); seen[agent.id] = true
          end
        end
      end
      local workspaces, byWorkspace = {}, {}
      for _, agent in ipairs(agents) do
        if agent.status ~= "closed" and not seen[agent.id] then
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
      render(M.config.newTaskKey, stateOf(tasks, permissions))

      for _, lead in ipairs(M.config.leads) do
        local mine = {}
        leadAgents[lead.hq] = nil
        for _, agent in ipairs(agents) do
          if hasLabel(agent, "role", "lead") and hasLabel(agent, "hq", lead.hq)
            and agent.status ~= "closed" then
            table.insert(mine, agent)
            leadAgents[lead.hq] = leadAgents[lead.hq] or agent.id
          end
        end
        render(lead.key, stateOf(mine, permissions))
      end
    end)
  end)
end

-- Inbox ---------------------------------------------------------------------

-- Jumps to the agent waiting for a decision, or brings Paseo forward.
function M.openInbox()
  if pendingAgentId then
    M.openAgent(pendingAgentId)
  else
    hs.application.launchOrFocus("Paseo")
  end
end

function M.start(tartarusProbe, options)
  probe = tartarusProbe
  for key, value in pairs(options or {}) do M.config[key] = value end

  probe.buttonHandlers[M.config.newTaskButton] = function(action)
    if action == "pressed" then M.newTask() end
  end
  probe.buttonHandlers[M.config.inboxButton] = function(action)
    if action == "pressed" then M.openInbox() end
  end
  for _, lead in ipairs(M.config.leads) do
    probe.buttonHandlers[lead.button] = function(action)
      if action == "pressed" then M.talkToLead(lead) end
    end
  end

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
