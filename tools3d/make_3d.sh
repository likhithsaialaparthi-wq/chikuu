#!/usr/bin/env bash
# Old visual-hull 3D build (kept for reference; the current model is tools3d/blender/build_surya.py).
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
D="$(dirname "$0")"
python "$D/make_3d.py" "$D/../art/surya/3d" "$USERPROFILE/Downloads/chikuu-3d/model" "$@"
