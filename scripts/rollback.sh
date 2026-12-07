#!/usr/bin/env bash
# Removes the init.lua link created by scripts/install.sh and restores the most
# recent backup. Leaves Hammerspoon and config/local untouched.
set -euo pipefail

HS_INIT="$HOME/.hammerspoon/init.lua"

if [ -L "$HS_INIT" ]; then
  rm "$HS_INIT"
  echo "removed link $HS_INIT"
fi

latest="$(ls -t "$HS_INIT".bak-* 2>/dev/null | head -1 || true)"
if [ -n "$latest" ]; then
  mv "$latest" "$HS_INIT"
  echo "restored $latest"
fi

osascript -e 'quit app "Hammerspoon"' >/dev/null 2>&1 || true
echo "Hammerspoon stopped. Its quit hook restored the Tartarus factory layout."
