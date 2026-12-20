#!/usr/bin/env bash
# Installs the app to ~/Applications, the hook CLI to ~/.claudicator/bin, wires the
# Claude Code hooks + statusline (backing up ~/.claude/settings.json), and launches the app.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh release

DEST_APP="$HOME/Applications/Claudicator.app"
HOOK_DIR="$HOME/.claudicator/bin"
mkdir -p "$HOME/Applications" "$HOOK_DIR"

pkill -x Claudicator 2>/dev/null || true
rm -rf "$DEST_APP"
cp -R build/Claudicator.app "$DEST_APP"
cp build/Claudicator.app/Contents/MacOS/claudicator-hook "$HOOK_DIR/claudicator-hook"

"$HOOK_DIR/claudicator-hook" install
open "$DEST_APP"
echo "Claudicator is running. New and existing Claude Code sessions will report to it."
