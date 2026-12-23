#!/usr/bin/env bash
# Removes the hooks/statusline from ~/.claude/settings.json (with backup), the login item, and the app.
set -euo pipefail
HOOK="$HOME/.seshicator/bin/seshicator-hook"
[[ -x "$HOOK" ]] && "$HOOK" uninstall
pkill -x Seshicator 2>/dev/null || true
for APP in "$HOME/Applications/Seshicator.app" "/Applications/Seshicator.app"; do
  [[ -d "$APP" ]] || continue
  "$APP/Contents/MacOS/Seshicator" --unregister-login-item
  rm -rf "$APP"
done
defaults delete local.seshicator 2>/dev/null || true
rm -rf "$HOME/.seshicator"
echo "Seshicator removed."
