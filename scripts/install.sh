#!/usr/bin/env bash
# Sets up the Tartarus keypad on this Mac: Hammerspoon, the init.lua link and
# the machine-local config. Safe to run again. Undo with scripts/rollback.sh.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
HS_DIR="$HOME/.hammerspoon"
HS_INIT="$HS_DIR/init.lua"
REPO_INIT="$REPO/macos/hammerspoon/init.lua"
CONFIG="$REPO/config/local/hammerspoon.lua"
EXAMPLE="$REPO/config/hammerspoon.example.lua"

step() { printf '\n== %s\n' "$1"; }
manual=()

[ "$(uname)" = "Darwin" ] || { echo "macOS only"; exit 1; }

step "Hammerspoon"
if [ -d /Applications/Hammerspoon.app ]; then
  echo "installed"
elif command -v brew >/dev/null; then
  brew install --cask hammerspoon
else
  echo "Homebrew not found. Install Hammerspoon from https://www.hammerspoon.org"
  exit 1
fi

step "paseo CLI"
PASEO_APP_CLI="/Applications/Paseo.app/Contents/Resources/bin/paseo"
if command -v paseo >/dev/null; then
  echo "found: $(command -v paseo)"
elif [ -x "$PASEO_APP_CLI" ]; then
  if mkdir -p "$HOME/.local/bin" 2>/dev/null && ln -sf "$PASEO_APP_CLI" "$HOME/.local/bin/paseo" 2>/dev/null; then
    echo "linked $HOME/.local/bin/paseo -> $PASEO_APP_CLI"
    case ":$PATH:" in
      *":$HOME/.local/bin:"*) ;;
      *) manual+=("Add ~/.local/bin to PATH in your shell profile so the paseo command works in terminals.") ;;
    esac
  else
    echo "could not link into ~/.local/bin (check its owner with: ls -ld ~/.local/bin)"
    manual+=("Optional: fix ~/.local/bin ownership (sudo chown -R \$(whoami) ~/.local) and run this script again. The keypad works without it.")
  fi
  export PATH="$HOME/.local/bin:$(dirname "$PASEO_APP_CLI"):$PATH"
else
  echo "Paseo app not found"
  manual+=("Install the Paseo app from its official site, then run this script again.")
fi

step "Paseo SDK bridge"
# Follows the latest SDK on purpose: no lockfile is committed, so this picks up
# the version that matches a freshly updated Paseo app.
if command -v npm >/dev/null; then
  (cd "$REPO/gateway" && npm install --no-audit --no-fund --silent) && echo "installed @getpaseo/client $(node -p "require('$REPO/gateway/node_modules/@getpaseo/client/package.json').version" 2>/dev/null)"
else
  echo "npm not found; the keypad will use the paseo CLI"
  manual+=("Optional: install Node.js 22.13+ and run this script again to enable the SDK bridge.")
fi

step "Razer Synapse"
if pgrep -f -i 'com.razer' >/dev/null; then
  echo "Razer processes are running. Synapse can conflict with hs.razer."
  manual+=("Uninstall Razer Synapse with its uninstaller in /Applications, then reboot.")
else
  echo "not running"
fi

step "init.lua link"
mkdir -p "$HS_DIR"
if [ -L "$HS_INIT" ] && [ "$(readlink "$HS_INIT")" = "$REPO_INIT" ]; then
  echo "already linked"
else
  if [ -e "$HS_INIT" ] || [ -L "$HS_INIT" ]; then
    backup="$HS_INIT.bak-$(date +%Y%m%d%H%M%S)"
    mv "$HS_INIT" "$backup"
    echo "backed up the old init.lua to $backup"
  fi
  ln -s "$REPO_INIT" "$HS_INIT"
  echo "linked $HS_INIT -> $REPO_INIT"
fi

step "machine-local config"
mkdir -p "$(dirname "$CONFIG")"
if [ -f "$CONFIG" ]; then
  echo "exists: $CONFIG"
else
  cp "$EXAMPLE" "$CONFIG"
  server_id=""
  if command -v paseo >/dev/null; then
    server_id="$(env -u PASEO_AGENT_ID -u PASEO_WORKSPACE_ID paseo status --json 2>/dev/null \
      | python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("serverId",""))' 2>/dev/null || true)"
  fi
  if [ -n "$server_id" ]; then
    sed -i '' "s/srv_REPLACE_ME/$server_id/" "$CONFIG"
    echo "created $CONFIG with serverId $server_id"
  else
    echo "created $CONFIG"
    manual+=("Set serverId in $CONFIG (paseo status --json shows it).")
  fi
fi

step "agent MCP (Linear, Slack)"
# Token-authenticated MCP servers in plugins/acp-tools, read from ~/.secrets.zsh.
# Installed for every Claude config dir found (default, CLAUDE_CONFIG_DIR, Orca
# profiles) and registered in Codex.
for var in LINEAR_API_KEY SLACK_USER_TOKEN; do
  if [ -z "$(zsh -c "print -r -- \${$var:-}")" ]; then
    manual+=("Add export $var=... to ~/.secrets.zsh (see README, agent MCP), then run this script again.")
  fi
done
if command -v claude >/dev/null; then
  dirs=("$HOME/.claude")
  [ -n "${CLAUDE_CONFIG_DIR:-}" ] && dirs+=("$CLAUDE_CONFIG_DIR")
  for d in "$HOME"/.claude-config/* "$HOME/Library/Application Support/orca/claude-profiles"/*/home; do
    [ -f "$d/settings.json" ] && dirs+=("$d")
  done
  seen="|"
  for d in "${dirs[@]}"; do
    case "$seen" in *"|$d|"*) continue ;; esac
    seen="$seen$d|"
    CLAUDE_CONFIG_DIR="$d" claude plugin marketplace add "$REPO" >/dev/null 2>&1 || true
    if CLAUDE_CONFIG_DIR="$d" claude plugin install acp-tools@agent-control-plane >/dev/null 2>&1 ||
       CLAUDE_CONFIG_DIR="$d" claude plugin update acp-tools@agent-control-plane >/dev/null 2>&1; then
      echo "acp-tools ready in ${d/#$HOME/~}"
    else
      echo "could not install acp-tools in ${d/#$HOME/~}"
    fi
  done
else
  echo "claude CLI not found; skipped the Claude plugin"
fi
codex_config="$HOME/.codex/config.toml"
if [ -f "$codex_config" ]; then
  for server in linear slack; do
    cmd="$REPO/plugins/acp-tools/bin/$server-mcp"
    if grep -q "^command = \"$cmd\"" "$codex_config"; then
      echo "codex $server already set"
    elif grep -q "^\[mcp_servers.$server\]" "$codex_config"; then
      manual+=("Codex already has [mcp_servers.$server]; point its command at $cmd.")
    else
      printf '\n[mcp_servers.%s]\ncommand = "%s"\nstartup_timeout_sec = 60\n' "$server" "$cmd" >> "$codex_config"
      echo "codex $server added"
    fi
  done
fi

step "restart Hammerspoon"
osascript -e 'quit app "Hammerspoon"' >/dev/null 2>&1 || true
sleep 2
# Start without agent variables so the keypad never acts as an agent.
env -u PASEO_AGENT_ID -u PASEO_WORKSPACE_ID -u PASEO_AGENT_CWD -u PASEO_THREAD_STORAGE \
  open -a Hammerspoon
echo "started"

manual+=("To use leads running on another Mac, set host (its pairing link) and serverId (its server id) in $CONFIG, then restart Hammerspoon.")
manual+=("Allow Hammerspoon in System Settings > Privacy & Security > Accessibility, then restart it.")
manual+=("Set up dictation: VoiceInk with Whisper large-v3-turbo, language Korean, realtime off, shortcut Fn, input MacBook microphone (see README).")

step "left for you"
for item in "${manual[@]}"; do printf -- '- %s\n' "$item"; done
printf '\nThen run scripts/doctor.sh to check everything.\n'
