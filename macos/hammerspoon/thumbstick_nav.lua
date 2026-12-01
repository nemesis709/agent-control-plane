-- App-aware thumbstick navigation for the Tartarus V2.
--
-- Load after tartarus_probe and agent_control from ~/.hammerspoon/init.lua:
--   thumbstickNav = require("thumbstick_nav")
--   thumbstickNav.start(tartarusProbe, agentControl)
--
-- Each app maps Up/Down/Left/Right to its own navigation. Shortcuts come from
-- the apps' menus (read with hs.application:getMenuItems on 2026-11-30) or are
-- the apps' documented keyboard shortcuts.

local M = {}

local function key(mods, name)
  return function() hs.eventtap.keyStroke(mods, name, 0) end
end

local agentControl = nil

M.bindings = {
  -- Slack: Option+Up/Down moves between channels; Cmd+[ / Cmd+] are History
  -- Back/Forward in the menu.
  Slack = {
    Up = key({ "alt" }, "up"),
    Down = key({ "alt" }, "down"),
    Left = key({ "cmd" }, "["),
    Right = key({ "cmd" }, "]"),
  },
  -- Paseo has no menu shortcut for sessions, so move with deep links instead.
  -- Up/Down walk all open sessions across workspaces; Left/Right move between
  -- the sessions of the workspace on screen. The workspace order is newest
  -- first, the reverse of Paseo's tabs, so Right steps back in that order.
  Paseo = {
    Up = function() agentControl.cycleSession(-1) end,
    Down = function() agentControl.cycleSession(1) end,
    Left = function() agentControl.cycleInWorkspace(1) end,
    Right = function() agentControl.cycleInWorkspace(-1) end,
  },
  -- Chrome: Left/Right switch tabs (Cmd+Option+Left/Right), Up/Down page.
  ["Google Chrome"] = {
    Up = key({}, "pageup"),
    Down = key({}, "pagedown"),
    Left = key({ "cmd", "alt" }, "left"),
    Right = key({ "cmd", "alt" }, "right"),
  },
  -- Notion: Left/Right switch tabs (Window > Show Previous/Next Tab), Up/Down page.
  Notion = {
    Up = key({}, "pageup"),
    Down = key({}, "pagedown"),
    Left = key({ "ctrl", "shift" }, "tab"),
    Right = key({ "ctrl" }, "tab"),
  },
  -- Outlook: Up/Down are View > Previous/Next item, Left/Right go to Mail and
  -- Calendar (View > Go To). Previous/Next Pane did not respond in practice.
  ["Microsoft Outlook"] = {
    Up = key({ "ctrl" }, "["),
    Down = key({ "ctrl" }, "]"),
    Left = key({ "cmd" }, "1"),
    Right = key({ "cmd" }, "2"),
  },
  -- Everything else: page through content and go back/forward.
  default = {
    Up = key({}, "pageup"),
    Down = key({}, "pagedown"),
    Left = key({ "cmd" }, "["),
    Right = key({ "cmd" }, "]"),
  },
}

local function frontAppName()
  local app = hs.application.frontmostApplication()
  return app and app:name() or ""
end

function M.handle(direction)
  local appBindings = M.bindings[frontAppName()] or M.bindings.default
  local action = appBindings[direction] or M.bindings.default[direction]
  if action then action() end
end

function M.start(probe, control)
  agentControl = control
  for _, direction in ipairs({ "Up", "Down", "Left", "Right" }) do
    probe.buttonHandlers[direction] = function(action)
      if action == "pressed" then M.handle(direction) end
    end
  end
end

return M
