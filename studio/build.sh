#!/usr/bin/env bash
# Chikuu content studio: keys + checks, tests, voice lines, pack manifests, review checklist.
# For real audio, run server/start.sh (with SARVAM_API_KEY in server/.env) in another window first.
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
cd "$(dirname "$0")/.." || exit 1
export PYTHONIOENCODING=utf-8
python studio/keys_and_collisions.py --quiet &&
python -m unittest discover -s studio &&
python studio/tts_build.py &&
python studio/build_pack.py &&
python studio/review_checklist.py &&
echo 'Content build OK.' || { echo 'Content build FAILED (see above).'; exit 1; }
