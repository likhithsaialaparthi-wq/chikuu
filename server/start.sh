#!/usr/bin/env bash
# Starts the Chikuu backend on http://localhost:8787 (Ctrl+C or close the window to stop).
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")" || exit 1
[ -d node_modules ] || { echo 'Installing packages...'; npm install --no-audit --no-fund || exit 1; }
[ -f .env ] || { echo 'No .env yet. Run setup.sh first.'; exit 1; }
node server.mjs
