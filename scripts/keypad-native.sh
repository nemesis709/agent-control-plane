#!/bin/zsh
# Builds, installs and switches the native keypad helper (macos/native acp-keypad).
#
#   scripts/keypad-native.sh build        build, bundle and sign "ACP Keypad.app"
#   scripts/keypad-native.sh native       make the Swift helper the keypad owner
#   scripts/keypad-native.sh hammerspoon  give the keypad back to Hammerspoon (rollback)
#   scripts/keypad-native.sh provider orca [bot names for keys 1 2 3]
#                                         drive Orca; names only the first time
#   scripts/keypad-native.sh provider paseo   drive Paseo again
#   scripts/keypad-native.sh status       owner, LaunchAgent, Secure Input, last log lines
#
# Exactly one program owns the keypad. config/local/keypad-owner holds
# "native" or "hammerspoon"; init.lua and acp-keypad both read it.
set -euo pipefail

REPO=${0:A:h:h}
NATIVE="$REPO/macos/native"
APP="$HOME/Applications/ACP Keypad.app"
BIN="$APP/Contents/MacOS/acp-keypad"
LABEL="com.agent-control-plane.keypad"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOGS="$HOME/Library/Logs/agent-control-plane"
OWNER_FILE="$REPO/config/local/keypad-owner"
DOMAIN="gui/$(id -u)"

build() {
  (cd "$NATIVE" && swift build -c release --product acp-keypad)
  mkdir -p "$APP/Contents/MacOS"
  # A new file, not an overwrite: the old one may be running.
  rm -f "$BIN"
  cp "$NATIVE/.build/release/acp-keypad" "$BIN"
  cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>ACP Keypad</string>
  <key>CFBundleExecutable</key><string>acp-keypad</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
  # A stable signing identity keeps the Input Monitoring and Accessibility
  # grants across rebuilds; ad-hoc signing would need new grants every build.
  local identity
  identity=$(security find-identity -p codesigning -v | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)
  codesign --force --sign "${identity:--}" --identifier "$LABEL" "$APP"
  echo "built $APP (signed by ${identity:-ad-hoc})"
}

write_plist() {
  mkdir -p "$LOGS"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$BIN</string><string>--repo</string><string>$REPO</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>ProcessType</key><string>Interactive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>StandardOutPath</key><string>$LOGS/keypad.out.log</string>
  <key>StandardErrorPath</key><string>$LOGS/keypad.out.log</string>
</dict></plist>
EOF
}

hs_reload() {
  if pgrep -xq Hammerspoon && command -v hs >/dev/null; then
    hs -c 'hs.reload()' >/dev/null 2>&1 || true
    sleep 2
  fi
}

native() {
  [[ -x "$BIN" ]] || build
  mkdir -p "${OWNER_FILE:h}"
  echo native > "$OWNER_FILE"
  # Hammerspoon releases the keypad on reload and then skips its modules.
  hs_reload
  write_plist
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "keypad owner: native ($LABEL)"
}

hammerspoon() {
  echo hammerspoon > "$OWNER_FILE"
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  # Clear the suppression in case the helper did not exit cleanly.
  hidutil property --matching '{"ProductID":0x022B}' --set '{"UserKeyMapping":[]}' >/dev/null
  if pgrep -xq Hammerspoon; then hs_reload; else open -a Hammerspoon; fi
  echo "keypad owner: hammerspoon"
}

# Changes the provider in the checkout the running keypad reads, which need not
# be this one, and restarts the keypad.
provider() {
  local repo
  repo=$(/usr/libexec/PlistBuddy -c "Print :ProgramArguments:2" "$PLIST")
  /usr/bin/python3 -I - "$repo/config/local/keypad.json" "$@" <<'EOF'
import json, os, subprocess, sys
path, name, bots = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "", sys.argv[3:]
if name not in ("orca", "paseo"):
    sys.exit("provider must be orca or paseo")
config = {}
if os.path.exists(path):
    with open(path) as f:
        config = json.load(f)
if name == "orca" and bots:
    orca = config.get("orcaPath") or "/Applications/Orca.app/Contents/Resources/bin/orca"
    out = subprocess.run([orca, "bot", "list", "--json"], capture_output=True, text=True, check=True).stdout
    ids = {bot["name"]: bot["id"] for bot in json.loads(out)["result"]["bots"]}
    missing = [bot for bot in bots if bot not in ids]
    if missing or len(bots) > 3:
        sys.exit("unknown bot or more than three: " + ", ".join(missing or bots))
    config["bots"] = [{"button": str(i + 1), "id": ids[bot]} for i, bot in enumerate(bots)]
if name == "orca" and not config.get("bots"):
    sys.exit("name the bots for keys 1 2 3: provider orca <name> <name> <name>")
config["provider"] = name
with open(path + ".new", "w") as f:
    json.dump(config, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(path + ".new", path)
EOF
  launchctl kickstart -k "$DOMAIN/$LABEL"
  echo "provider: $1 ($repo/config/local/keypad.json)"
}

state() {
  echo "owner: $(cat "$OWNER_FILE" 2>/dev/null || echo 'unset (hammerspoon)')"
  launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E '^\s+(state|pid|last exit code)' || echo "LaunchAgent: not loaded"
  pgrep -xq Hammerspoon && echo "Hammerspoon: running" || echo "Hammerspoon: not running"
  ioreg -l -w 0 | grep -o '"kCGSSessionSecureInputPID"=[0-9]*' | head -1 || echo "secure input: off"
  pkill -USR1 -x acp-keypad 2>/dev/null && sleep 0.3 || true
  tail -n 15 "$LOGS/keypad.log" 2>/dev/null || true
}

case "${1:-}" in
  build) build ;;
  native) native ;;
  hammerspoon) hammerspoon ;;
  provider) shift; provider "$@" ;;
  status) state ;;
  *) sed -n '2,13p' "$0"; exit 64 ;;
esac
