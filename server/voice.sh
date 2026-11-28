#!/usr/bin/env bash
# Talk to Surya without the app: --wav file.wav | --text "..." | --chat  [--lang te-IN|hi-IN] [--out reply.wav] [--play]
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")" || exit 1
[ -d node_modules ] || { echo "Installing packages..."; npm install --no-audit --no-fund || exit 1; }
if [ $# -eq 0 ]; then set -- --chat; fi
node tools/voice_loop.mjs "$@"
