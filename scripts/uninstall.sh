#!/usr/bin/env bash
# Removes the hooks/statusline from ~/.claude/settings.json (with backup), the login item, and the app.
set -euo pipefail
HOOK="$HOME/.seshicator/bin/seshicator-hook"
[[ -x "$HOOK" ]] && "$HOOK" uninstall
pkill -x Seshicator 2>/dev/null || true
APP_BIN="$HOME/Applications/Seshicator.app/Contents/MacOS/Seshicator"
[[ -x "$APP_BIN" ]] && "$APP_BIN" --unregister-login-item
rm -rf "$HOME/Applications/Seshicator.app" "$HOME/.seshicator"
echo "Seshicator removed."
