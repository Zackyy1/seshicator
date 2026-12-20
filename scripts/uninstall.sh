#!/usr/bin/env bash
# Removes the hooks/statusline from ~/.claude/settings.json (with backup), the login item, and the app.
set -euo pipefail
HOOK="$HOME/.claudicator/bin/claudicator-hook"
[[ -x "$HOOK" ]] && "$HOOK" uninstall
pkill -x Claudicator 2>/dev/null || true
APP_BIN="$HOME/Applications/Claudicator.app/Contents/MacOS/Claudicator"
[[ -x "$APP_BIN" ]] && "$APP_BIN" --unregister-login-item
rm -rf "$HOME/Applications/Claudicator.app" "$HOME/.claudicator"
echo "Claudicator removed."
