#!/usr/bin/env bash
# Launches the promo stage, records exactly its window rect, writes raw.mov.
set -euo pipefail
OUT="$1"; BIN="$2"
LOG=$(mktemp)
"$BIN" --promo > "$LOG" 2>/dev/null &
PID=$!
for _ in $(seq 1 50); do grep -q PROMO_RECT "$LOG" && break; sleep 0.1; done
RECT=$(grep PROMO_RECT "$LOG" | awk '{print $2}')
echo "rect=$RECT"
rm -f "$OUT"
screencapture -x -v -V 15 -R "$RECT" "$OUT"
wait $PID 2>/dev/null || true
