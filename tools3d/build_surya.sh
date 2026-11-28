#!/usr/bin/env bash
# Rebuilds the 3D Surya in Blender (GLB + renders), then regenerates docs/surya-3d.html.
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")/.." || exit 1
BLENDER="${BLENDER:-C:/dev/blender/blender-4.5.17-windows-x64/blender.exe}"
"$BLENDER" -b --factory-startup --python tools3d/blender/build_surya.py -- --poses &&
python tools3d/make_viewer.py
