#!/usr/bin/env bash
# Runs tools/stream.mjs (pass the same arguments as stream.cmd).
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
node "$(dirname "$0")/tools/stream.mjs" "$@"
