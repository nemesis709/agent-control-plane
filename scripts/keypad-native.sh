#!/bin/zsh
# Builds, installs and switches the native keypad helper (macos/native acp-keypad).
#
#   scripts/keypad-native.sh build        build, bundle and sign "ACP Keypad.app"
#   scripts/keypad-native.sh native       make the Swift helper the keypad owner
#   scripts/keypad-native.sh hammerspoon  give the keypad back to Hammerspoon (rollback)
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
  status) state ;;
  *) sed -n '2,10p' "$0"; exit 64 ;;
esac
