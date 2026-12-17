-- Hammerspoon entry point for agent-control-plane.
--
-- scripts/install.sh links ~/.hammerspoon/init.lua to this file. Machine-specific
-- values live in config/local/hammerspoon.lua (gitignored); copy
-- config/hammerspoon.example.lua to create it.

-- Enables the `hs` command-line tool used by scripts/doctor.sh.
require("hs.ipc")

-- Resolve the repository from this file's real path, so the symlink in
-- ~/.hammerspoon works from any checkout location.
local thisFile = hs.fs.pathToAbsolute(debug.getinfo(1, "S").source:sub(2))
local moduleDir = thisFile:match("^(.*)/[^/]+$")
local repoDir = moduleDir:match("^(.*)/macos/hammerspoon$")
package.path = moduleDir .. "/?.lua;" .. package.path

local function loadConfig()
  local path = repoDir .. "/config/local/hammerspoon.lua"
  if not hs.fs.attributes(path) then
    hs.alert.show("agent-control-plane: config/local/hammerspoon.lua 가 없어. scripts/install.sh 를 실행해줘", 6)
    return nil
  end
  local ok, config = pcall(dofile, path)
  if not ok or type(config) ~= "table" then
    hs.alert.show("agent-control-plane: 설정 파일을 읽지 못했어: " .. tostring(config), 6)
    return nil
  end
  return config
end

local config = loadConfig() or {}

-- Exactly one program owns the keypad. When config/local/keypad-owner says
-- "native", the Swift helper (scripts/keypad-native.sh) owns it and these
-- modules stay off.
local ownerFile = io.open(repoDir .. "/config/local/keypad-owner")
if ownerFile then
  local owner = (ownerFile:read("*l") or ""):match("^%s*(.-)%s*$")
  ownerFile:close()
  if owner == "native" then
    print("agent-control-plane: keypad owned by the native helper, modules not loaded")
    return
  end
end

tartarusProbe = require("tartarus_probe")
tartarusProbe.start()

local agentOptions = config.agent or {}
agentOptions.projects = agentOptions.projects or {
  { name = "agent-control-plane", cwd = repoDir },
}
-- The SDK bridge runs only when the gateway dependencies are installed
-- (scripts/install.sh runs npm install); otherwise the keypad uses the CLI.
local bridgeScript = repoDir .. "/gateway/src/bridge.ts"
if hs.fs.attributes(repoDir .. "/gateway/node_modules/@getpaseo/client") and agentOptions.bridgeScript == nil then
  agentOptions.bridgeScript = bridgeScript
end
agentControl = require("agent_control")
agentControl.start(tartarusProbe, agentOptions)

thumbstickNav = require("thumbstick_nav")
thumbstickNav.start(tartarusProbe, agentControl)
