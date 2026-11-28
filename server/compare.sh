#!/usr/bin/env bash
# Runs tools/chat_compare.mjs (pass the same arguments as compare.cmd).
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")" || exit 1
[ -d node_modules ] || { echo 'Installing packages...'; npm install --no-audit --no-fund || exit 1; }
node tools/chat_compare.mjs "$@"
