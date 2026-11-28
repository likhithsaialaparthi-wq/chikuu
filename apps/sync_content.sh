#!/usr/bin/env bash
# Copies the shared word lists (content/) into both apps' assets. Rebuild the APKs afterwards.
pause_end() { s=$?; if [ -t 0 ] && [ -z "$CHIKUU_NO_PAUSE" ]; then echo; read -rp "Done. Press Enter to close..." _; fi; exit $s; }
trap pause_end EXIT
ROOT="$(dirname "$0")/.."
for a in phone tv; do
  mkdir -p "$ROOT/apps/$a/assets/content" || exit 1
  cp "$ROOT/content/words.json" "$ROOT/content/categories.json" "$ROOT/apps/$a/assets/content/" || exit 1
done
echo 'Copied words.json and categories.json into apps/phone and apps/tv.'
