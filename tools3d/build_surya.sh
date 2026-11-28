#!/usr/bin/env bash
# Rebuilds the 3D Surya in Blender (GLB + renders), projects the Gemini pictures onto it (surya_baked.glb), then regenerates docs/surya-3d.html.
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")/.." || exit 1
BLENDER="${BLENDER:-C:/dev/blender/blender-4.5.17-windows-x64/blender.exe}"
"$BLENDER" -b --factory-startup --python tools3d/blender/build_surya.py -- --poses &&
"$BLENDER" -b --factory-startup --python tools3d/blender/bake_views.py -- art/surya/3d/model/surya_prim.glb art/surya/3d/model/surya_baked.glb --only armR --size 1024 &&   # trial: one arm; drop --only/--size for the whole toy
python tools3d/make_viewer.py
