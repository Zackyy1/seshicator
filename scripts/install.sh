#!/usr/bin/env bash
# Installs the app to ~/Applications, the hook CLI to ~/.seshicator/bin, wires the
# Claude Code hooks + statusline (backing up ~/.claude/settings.json), and launches the app.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh release

DEST_APP="$HOME/Applications/Seshicator.app"
HOOK_DIR="$HOME/.seshicator/bin"
mkdir -p "$HOME/Applications" "$HOOK_DIR"

pkill -x Seshicator 2>/dev/null || true
rm -rf "$DEST_APP"
cp -R build/Seshicator.app "$DEST_APP"
cp build/Seshicator.app/Contents/MacOS/seshicator-hook "$HOOK_DIR/seshicator-hook"

"$HOOK_DIR/seshicator-hook" install
open "$DEST_APP"
echo "Seshicator is running. New and existing Claude Code sessions will report to it."
