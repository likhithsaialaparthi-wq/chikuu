#!/usr/bin/env bash
# One click: starts the Chikuu server and opens the Lab page. Close this window to stop the server.
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")/server" || exit 1
(sleep 4; cmd.exe //c start "" "http://localhost:8787/lab") &
CHIKUU_NO_PAUSE=1 ./start.sh
