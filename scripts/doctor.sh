#!/usr/bin/env bash
# Checks the Tartarus keypad setup on this Mac. Read-only. Exit code 1 when a
# required check fails.
set -uo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="$REPO/config/local/hammerspoon.lua"
failures=0

ok()   { printf '  ok    %s\n' "$1"; }
warn() { printf '  warn  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; failures=$((failures + 1)); }

# Runs Lua in Hammerspoon with a timeout and prints the result. The first call
# after a while can come back empty, so retry once.
hs_eval() {
  local out
  out="$(timeout 8 hs -c "$1" 2>/dev/null | tail -1)"
  [ -n "$out" ] || out="$(timeout 8 hs -c "$1" 2>/dev/null | tail -1)"
  printf '%s' "$out"
}

echo "Device"
if system_profiler SPUSBDataType SPUSBHostDataType 2>/dev/null | grep -q "Razer Tartarus V2"; then
  ok "Tartarus V2 connected over USB"
else
  fail "Tartarus V2 not found over USB"
fi
if pgrep -f -i 'com.razer' >/dev/null; then
  warn "Razer processes running; Synapse can conflict with hs.razer"
else
  ok "no Razer Synapse processes"
fi

echo "Hammerspoon"
if [ -d /Applications/Hammerspoon.app ]; then ok "installed"; else fail "not installed (run scripts/install.sh)"; fi
if pgrep -f Hammerspoon.app/Contents/MacOS >/dev/null; then ok "running"; else fail "not running"; fi
if [ "$(readlink "$HOME/.hammerspoon/init.lua" 2>/dev/null)" = "$REPO/macos/hammerspoon/init.lua" ]; then
  ok "init.lua linked to this repo"
else
  fail "~/.hammerspoon/init.lua is not linked to this repo (run scripts/install.sh)"
fi
if [ -f "$CONFIG" ]; then
  if grep -q srv_REPLACE_ME "$CONFIG"; then fail "serverId not set in $CONFIG"; else ok "config/local/hammerspoon.lua present"; fi
  # Syntax check through Hammerspoon's Lua; quoted values are masked so a
  # pairing link never reaches the terminal.
  syntax="$(hs_eval "local f,e=loadfile('$CONFIG'); return e and tostring(e):gsub('\"[^\"]*\"','\"…\"') or 'ok'")"
  case "$syntax" in
    ok) ok "config/local/hammerspoon.lua parses" ;;
    "") warn "could not check config syntax (Hammerspoon not reachable)" ;;
    *) fail "config syntax error: $syntax (check quotes and commas)" ;;
  esac
else
  fail "config/local/hammerspoon.lua missing (run scripts/install.sh)"
fi

if command -v hs >/dev/null && [ "$(hs_eval 'return "pong"')" = "pong" ]; then
  ok "hs command reaches Hammerspoon"
  [ "$(hs_eval 'return tostring(hs.accessibilityState())')" = "true" ] \
    && ok "Accessibility permission granted" \
    || fail "Accessibility permission missing (System Settings > Privacy & Security)"
  [ "$(hs_eval 'return tostring(tartarusProbe ~= nil and tartarusProbe.device ~= nil)')" = "true" ] \
    && ok "hs.razer attached to the Tartarus" \
    || fail "hs.razer has no device"
  [ "$(hs_eval 'return tostring(tartarusProbe ~= nil and tartarusProbe.suppressing == true)')" = "true" ] \
    && ok "factory key output suppressed" \
    || fail "factory key output not suppressed (keys may type letters)"
  [ "$(hs_eval 'return tostring(os.getenv("PASEO_AGENT_ID"))')" = "nil" ] \
    && ok "Hammerspoon has no inherited agent variables" \
    || warn "Hammerspoon inherited PASEO_AGENT_ID (restart it with scripts/install.sh)"
else
  fail "hs command cannot reach Hammerspoon"
fi

echo "Paseo"
[ -x "$HOME/.local/bin/paseo" ] && export PATH="$HOME/.local/bin:$PATH"
if ! command -v paseo >/dev/null && [ -x /Applications/Paseo.app/Contents/Resources/bin/paseo ]; then
  warn "paseo is not on PATH; using the copy inside Paseo.app (run scripts/install.sh to link it)"
  export PATH="/Applications/Paseo.app/Contents/Resources/bin:$PATH"
fi
if command -v paseo >/dev/null; then
  ok "paseo CLI found"
  # Use the same daemon as the keypad: config host when set, else this Mac.
  host="$(hs_eval 'return agentControl and agentControl.config.host or ""')"
  host_args=()
  if [ -n "$host" ]; then
    host_args=(--host "$host")
    ok "keypad targets a remote Paseo daemon (host set in config)"
  else
    ok "keypad targets this Mac's Paseo daemon"
  fi
  leads="$(env -u PASEO_AGENT_ID -u PASEO_WORKSPACE_ID paseo ls -g --json --label role=lead ${host_args[@]+"${host_args[@]}"} 2>/dev/null \
    | python3 -I -c 'import json,sys; print(" ".join(sorted(a["labels"].get("hq","?") for a in json.load(sys.stdin))))' 2>/dev/null)"
  if [ -n "$leads" ]; then
    ok "lead agents: $leads"
  elif [ -z "$host" ]; then
    warn "no lead agents on this Mac; if the leads run on another Mac, set host and serverId in config/local/hammerspoon.lua"
  else
    fail "no lead agents on the configured host (check the pairing link and that the other Mac is awake)"
  fi
else
  fail "paseo CLI not found"
fi

echo "Voice"
if pgrep -f VoiceInk.app/Contents/MacOS >/dev/null; then
  ok "VoiceInk running"
  python3 -I - <<'EOF'
import json, plistlib, subprocess
try:
    raw = subprocess.run(["defaults", "export", "com.prakashjoshipax.VoiceInk", "-"], capture_output=True, check=True).stdout
    prefs = plistlib.loads(raw)
    mode = json.loads(prefs["modeConfigurationsV2"])[0]
    model, lang = mode.get("selectedTranscriptionModelName"), mode.get("selectedLanguage")
    status = "ok  " if lang == "ko" else "warn"
    print(f"  {status}  dictation mode: model={model} language={lang} realtime={mode.get('isRealtimeTranscriptionEnabled')}")
    print(f"  ok    input device: {prefs.get('audioInputMode', '?')}")
except Exception as error:
    print(f"  warn  could not read VoiceInk settings: {error}")
EOF
elif pgrep -f -i 'Typeless.app/Contents/MacOS/Typeless$' >/dev/null; then
  ok "Typeless running"
else
  warn "no dictation app running (VoiceInk or Typeless)"
fi

echo
if [ "$failures" -eq 0 ]; then echo "All required checks passed."; else echo "$failures required check(s) failed."; fi
[ "$failures" -eq 0 ]
