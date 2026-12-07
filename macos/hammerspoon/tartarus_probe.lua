-- Phase 0 feasibility probe for the Razer Tartarus V2 via hs.razer.
--
-- Load from ~/.hammerspoon/init.lua:
--   package.path = "<repo>/macos/hammerspoon/?.lua;" .. package.path
--   tartarusProbe = require("tartarus_probe")
--   tartarusProbe.start()
--
-- Events are appended to /tmp/tartarus-probe.log (button names only, never typed text).

local M = {}

M.logPath = "/tmp/tartarus-probe.log"
M.device = nil
M.suppressing = false

local function log(message)
  local line = os.date("%Y-%m-%dT%H:%M:%S") .. " " .. message
  local file = io.open(M.logPath, "a")
  if file then
    file:write(line, "\n")
    file:close()
  end
end

-- Voice trigger experiment. "fn" holds a synthetic Fn (the default shortcut of
-- Typeless and the one set in VoiceInk); "macos" taps Control twice, which macOS Dictation accepts as its
-- shortcut when set to "Press Control Key Twice". The thumb key 20 triggers it.
M.voiceButton = "20"
M.voiceTool = "fn"

local function postKey(key, down)
  hs.eventtap.event.newKeyEvent(hs.keycodes.map[key], down):post()
end

function M.voiceHold(down)
  if M.voiceTool == "fn" then
    postKey("fn", down)
    log("voice fn=" .. (down and "down" or "up"))
  elseif down then
    postKey("ctrl", true); postKey("ctrl", false)
    hs.timer.usleep(80000)
    postKey("ctrl", true); postKey("ctrl", false)
    log("voice macos ctrl-ctrl")
  end
end


local function onPress(fn)
  return function(action)
    if action == "pressed" then fn() end
  end
end

-- Wheel: a click toggles Mission Control; turning it switches apps. The first
-- tick opens the Cmd+Tab switcher with Cmd held, each tick moves one app, and
-- a pause of M.appSwitchIdleSeconds releases Cmd to pick the highlighted app.
-- The mouse handles scrolling.
M.appSwitchIdleSeconds = 0.6
local switcher = { open = false, timer = nil }

local function closeSwitcher()
  if not switcher.open then return end
  switcher.open = false
  if switcher.timer then switcher.timer:stop(); switcher.timer = nil end
  hs.eventtap.event.newKeyEvent(hs.keycodes.map.cmd, false):post()
end

local function stepSwitcher(backward)
  if not switcher.open then
    switcher.open = true
    hs.eventtap.event.newKeyEvent(hs.keycodes.map.cmd, true):post()
  end
  local modifiers = backward and { "cmd", "shift" } or { "cmd" }
  hs.eventtap.event.newKeyEvent(modifiers, "tab", true):post()
  hs.eventtap.event.newKeyEvent(modifiers, "tab", false):post()
  if switcher.timer then switcher.timer:stop() end
  switcher.timer = hs.timer.doAfter(M.appSwitchIdleSeconds, closeSwitcher)
end

local function scrollWheel(action)
  if action == "pressed" then
    closeSwitcher()
    hs.spaces.toggleMissionControl()
  elseif action == "down" then
    stepSwitcher(false)
  elseif action == "up" then
    stepSwitcher(true)
  end
end

M.systemActions = {
  ["Scroll Wheel"] = scrollWheel,
  -- Row 2: tabs and windows (row 3, under the resting fingers, holds the agent keys).
  ["6"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "t") end),
  ["7"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "z") end),
  -- Window halves through Magnet's own shortcuts (Ctrl+Option+Left/Right).
  ["8"] = onPress(function() hs.eventtap.keyStroke({ "ctrl", "alt" }, "left") end),
  ["9"] = onPress(function() hs.eventtap.keyStroke({ "ctrl", "alt" }, "right") end),
  -- Key 15 closes the window or tab; key 10 is free.
  ["15"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "w") end),
  -- Bottom row: select all, copy, paste, Return.
  ["16"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "a") end),
  ["17"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "c") end),
  ["18"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "v") end),
  ["19"] = onPress(function() hs.eventtap.keyStroke({}, "return") end),
}

-- Other modules (agent_control) register handlers here: name -> fn(action).
M.buttonHandlers = {}

local lastButtonAt = hs.timer.secondsSinceEpoch()

local function onButton(_, buttonName, buttonAction)
  lastButtonAt = hs.timer.secondsSinceEpoch()
  log(string.format("event button=%s action=%s", tostring(buttonName), tostring(buttonAction)))
  local systemAction = M.systemActions[buttonName]
  if systemAction then systemAction(buttonAction) end
  local handler = M.buttonHandlers[buttonName]
  if handler then
    local ok, err = pcall(handler, buttonAction)
    if not ok then log("error handler button=" .. buttonName .. " " .. tostring(err)) end
  end
  if buttonName == M.voiceButton then
    if buttonAction == "pressed" then M.voiceHold(true) end
    if buttonAction == "released" then M.voiceHold(false) end
  end
end

-- Suppress factory key output as soon as the device attaches, so keys never
-- type their default characters (key 13 types "s", or "ㄴ" in Korean input).
M.suppressOnAttach = true

local function attach(device)
  M.device = device
  device:callback(onButton)
  log("connected name=" .. tostring(device:name()))
  if M.suppressOnAttach then M.suppress(true) end
end

local function onDiscovery(connected, device)
  if connected then
    attach(device)
  else
    log("disconnected")
    M.device = nil
  end
end

function M.start()
  -- Suppression is a hidutil UserKeyMapping that outlives Hammerspoon, so restore
  -- the factory layout on quit or reload to keep the keypad usable as a fallback.
  local previousShutdown = hs.shutdownCallback
  hs.shutdownCallback = function()
    closeSwitcher()
    if M.suppressing then M.suppress(false) end
    if previousShutdown then previousShutdown() end
  end

  if M.relaunchTimer then M.relaunchTimer:stop() end
  M.relaunchTimer = hs.timer.doEvery(60, function() M.relaunchWhenIdle() end)

  hs.razer.init(onDiscovery)
  log("started devices=" .. tostring(hs.razer.numDevices()))
  if M.device == nil and hs.razer.numDevices() > 0 then
    local device = hs.razer.getDevice(1)
    if device then attach(device) end
  end
end

local function requireDevice()
  if M.device == nil then
    log("error no device")
    return nil
  end
  return M.device
end

-- Stop the keys from typing their factory defaults (true) or restore them (false).
function M.suppress(enabled)
  local device = requireDevice()
  if not device then return false end
  -- Returns the device object first, then the success flag.
  local _, ok = device:defaultKeyboardLayout(not enabled)
  M.suppressing = enabled and ok == true
  log(string.format("suppress enabled=%s ok=%s", tostring(enabled), tostring(ok)))
  return ok
end

-- Proposed status colours from the README: running, decision, done, failed.
-- Use only 0 or 1 per channel: on a real Tartarus V2 (2026-11-30) green = 0.8
-- rendered as no green at all, so { 1, 0.8, 0 } showed red instead of yellow.
-- hs.razer opens the USB device on every backlight call and leaves about ten
-- IOKit connections open each time (measured 2026-12-03: 11 calls, 85 -> 195).
-- After a few thousand, opening the device blocks the main thread and the
-- whole keypad freezes. Only a new process frees them, so after
-- M.relaunchAfterCalls calls Hammerspoon relaunches itself once the keypad
-- and the Mac have been idle for M.relaunchIdleSeconds.
M.relaunchAfterCalls = 200
M.relaunchIdleSeconds = 120
-- A config reload keeps the process, and with it the leaked connections, so
-- the count survives reloads: it is stored with the process id and reset only
-- by a new process (2026-12-04: three reloads reset it while leaks piled up).
local CALLS_SETTINGS = "agentControlPlane.backlightCalls"
local saved = hs.settings.get(CALLS_SETTINGS)
local pid = hs.processInfo.processID
M.backlightCalls = (type(saved) == "table" and saved.pid == pid and tonumber(saved.calls)) or 0

local function countBacklightCall()
  M.backlightCalls = M.backlightCalls + 1
  hs.settings.set(CALLS_SETTINGS, { pid = pid, calls = M.backlightCalls })
end

function M.relaunchWhenIdle()
  if M.backlightCalls < M.relaunchAfterCalls then return end
  local sinceButton = hs.timer.secondsSinceEpoch() - lastButtonAt
  if sinceButton < M.relaunchIdleSeconds or hs.host.idleTime() < M.relaunchIdleSeconds then return end
  log("relaunch backlightCalls=" .. M.backlightCalls)
  hs.relaunch()
end

M.statusColors = {
  running = { red = 0, green = 0, blue = 1, alpha = 1 },
  decision = { red = 1, green = 1, blue = 0, alpha = 1 },
  done = { red = 0, green = 1, blue = 0, alpha = 1 },
  failed = { red = 1, green = 0, blue = 0, alpha = 1 },
}

-- backlightsCustom takes a 4x6 grid (24 slots). Rows 1-3 use 5 slots and leave the
-- 6th empty; row 4 uses all 6 (see the hs.razer unit tests).
-- Physical layout: keys 1-15 in three rows of five, keys 16-19 in row four, and
-- the thumb key 20. Checked on a real Tartarus V2 (2026-11-30): keys 16-19 are
-- slots 19-22 and the thumb key 20 is slot 24, and slot 23 is the scroll wheel.
local function slotForKey(index)
  if index == 20 then return 24 end
  local row = math.floor((index - 1) / 5)
  local column = (index - 1) % 5
  return row * 6 + column + 1
end

-- Builds the 24-slot table, leaving the unused slots 6, 12 and 18 nil.
local function gridColors(colorForSlot)
  local colors = {}
  for slot = 1, 24 do
    if slot ~= 6 and slot ~= 12 and slot ~= 18 then
      colors[slot] = colorForSlot(slot)
    end
  end
  return colors
end

function M.status(name)
  local device = requireDevice()
  if not device then return false end
  local _, ok, err
  if name == "idle" then
    _, ok, err = device:backlightsOff()
    countBacklightCall()
  else
    local color = M.statusColors[name]
    if not color then
      log("error unknown status=" .. tostring(name))
      return false
    end
    _, ok, err = device:backlightsStatic(color)
    countBacklightCall()
  end
  log(string.format("status name=%s ok=%s err=%s", name, tostring(ok), tostring(err)))
  return ok
end

-- Light a single key (1-20, top to bottom, left to right) to map key positions.
function M.lightKey(index)
  local device = requireDevice()
  if not device then return false end
  local off = { red = 0, green = 0, blue = 0, alpha = 1 }
  local target = slotForKey(index)
  local colors = gridColors(function(slot)
    return slot == target and M.statusColors.decision or off
  end)
  local _, ok, err = device:backlightsCustom(colors)
  countBacklightCall()
  log(string.format("lightKey index=%d ok=%s err=%s", index, tostring(ok), tostring(err)))
  return ok
end

-- Per-key colours. Keys without a colour use M.baseColor.
M.baseColor = { red = 0, green = 0, blue = 0, alpha = 1 }
M.keyColors = {}

-- Sets several keys at once (index -> colour) with a single backlight call.
function M.setKeyColors(changes)
  local device = requireDevice()
  if not device then return false end
  for index, color in pairs(changes) do M.keyColors[index] = color end
  local slots = {}
  for key = 1, 20 do slots[slotForKey(key)] = key end
  local colors = gridColors(function(slot)
    local key = slots[slot]
    return (key and M.keyColors[key]) or M.baseColor
  end)
  local _, ok = device:backlightsCustom(colors)
  countBacklightCall()
  return ok
end

function M.setKeyColor(index, color)
  return M.setKeyColors({ [index] = color })
end

function M.stop()
  if M.device then
    if M.suppressing then M.suppress(false) end
    M.device:backlightsSpectrum()
    M.device:callback(nil)
  end
  log("stopped")
end

return M
