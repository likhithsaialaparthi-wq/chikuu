#!/usr/bin/env bash
# First-time setup: installs packages and creates .env, then opens it in Notepad.
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")" || exit 1
[ -d node_modules ] || { echo 'Installing packages...'; npm install --no-audit --no-fund || exit 1; }
node tools/setup.mjs && notepad.exe .env
