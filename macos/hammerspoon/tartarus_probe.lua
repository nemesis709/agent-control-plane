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

-- The Tartarus wheel scrolls in the same direction as the trackpad. Synthetic
-- scroll events skip macOS natural scrolling, so apply it here.
M.scrollLinesPerTick = 3

local function naturalScrolling()
  local value = hs.execute("defaults read -g com.apple.swipescrolldirection 2>/dev/null")
  return not value:match("^0")
end

-- Wheel click opens the app switcher (Cmd+Tab) and keeps Cmd held: turning
-- the wheel moves through apps, and a second wheel click or a mouse click
-- picks one. It closes by itself after M.appSwitcherTimeout seconds.
M.appSwitcherTimeout = 8
local switcher = { open = false, timer = nil, mouseTap = nil }

local function closeSwitcher()
  if not switcher.open then return end
  switcher.open = false
  if switcher.timer then switcher.timer:stop(); switcher.timer = nil end
  if switcher.mouseTap then switcher.mouseTap:stop(); switcher.mouseTap = nil end
  hs.eventtap.event.newKeyEvent(hs.keycodes.map.cmd, false):post()
end

local function stepSwitcher(modifiers)
  hs.eventtap.event.newKeyEvent(modifiers, "tab", true):post()
  hs.eventtap.event.newKeyEvent(modifiers, "tab", false):post()
  if switcher.timer then switcher.timer:stop() end
  switcher.timer = hs.timer.doAfter(M.appSwitcherTimeout, closeSwitcher)
end

local function openSwitcher()
  switcher.open = true
  hs.eventtap.event.newKeyEvent(hs.keycodes.map.cmd, true):post()
  stepSwitcher({ "cmd" })
  -- A mouse click on an app in the switcher picks it; release Cmd right after.
  switcher.mouseTap = hs.eventtap.new({ hs.eventtap.event.types.leftMouseUp }, function()
    hs.timer.doAfter(0.05, closeSwitcher)
    return false
  end):start()
end

local function scrollWheel(action)
  if action == "pressed" then
    if switcher.open then closeSwitcher() else openSwitcher() end
    return
  end
  local direction = (action == "up" and 1) or (action == "down" and -1) or 0
  if direction == 0 then return end
  if switcher.open then
    stepSwitcher(direction < 0 and { "cmd" } or { "cmd", "shift" })
    return
  end
  if naturalScrolling() then direction = -direction end
  hs.eventtap.event.newScrollEvent({ 0, direction * M.scrollLinesPerTick }, {}, "line"):post()
end

M.systemActions = {
  ["Scroll Wheel"] = scrollWheel,
  -- Row 3: tabs and windows (row 2 holds the agent keys).
  ["11"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "t") end),
  ["12"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "z") end),
  -- Window halves through Magnet's own shortcuts (Ctrl+Option+Left/Right).
  ["13"] = onPress(function() hs.eventtap.keyStroke({ "ctrl", "alt" }, "left") end),
  ["14"] = onPress(function() hs.eventtap.keyStroke({ "ctrl", "alt" }, "right") end),
  ["15"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "w") end),
  ["10"] = onPress(function() hs.spaces.toggleMissionControl() end),
  -- Bottom row: select all, copy, paste, Return.
  ["16"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "a") end),
  ["17"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "c") end),
  ["18"] = onPress(function() hs.eventtap.keyStroke({ "cmd" }, "v") end),
  ["19"] = onPress(function() hs.eventtap.keyStroke({}, "return") end),
}

-- Other modules (agent_control) register handlers here: name -> fn(action).
M.buttonHandlers = {}

local function onButton(_, buttonName, buttonAction)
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
  else
    local color = M.statusColors[name]
    if not color then
      log("error unknown status=" .. tostring(name))
      return false
    end
    _, ok, err = device:backlightsStatic(color)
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
  log(string.format("lightKey index=%d ok=%s err=%s", index, tostring(ok), tostring(err)))
  return ok
end

-- Per-key colours. Keys without a colour use M.baseColor.
M.baseColor = { red = 0, green = 0, blue = 0, alpha = 1 }
M.keyColors = {}

function M.setKeyColor(index, color)
  local device = requireDevice()
  if not device then return false end
  M.keyColors[index] = color
  local slots = {}
  for key = 1, 20 do slots[slotForKey(key)] = key end
  local colors = gridColors(function(slot)
    local key = slots[slot]
    return (key and M.keyColors[key]) or M.baseColor
  end)
  local _, ok = device:backlightsCustom(colors)
  return ok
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
