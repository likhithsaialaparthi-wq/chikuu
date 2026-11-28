"""Write the content-pack manifests (LLD 15.1).

One pack per language, `<lang>-core`, manifest at content/<lang>/manifest.json:
  {"pack":"te-core","version":N,"proto":1,"files":[{"path","sha256","bytes"}...],"requires":[]}
Paths are relative to content/. The TV copies everything except paths under audio/ (LLD 15.1).
`version` goes up by one whenever the file list or any file's hash changes.

Run (after keys_and_collisions.py and tts_build.py):  python studio/build_pack.py [--lang te hi kn]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTENT = ROOT / "content"
PROTO = 1


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def pack_files(lang: str) -> list[Path]:
    files = [CONTENT / "words.json", CONTENT / "categories.json"]
    files += sorted(p for p in (CONTENT / lang).iterdir() if p.is_file() and p.name != "manifest.json")
    audio = CONTENT / "audio" / lang
    if audio.exists():
        files += sorted(p for p in audio.iterdir()
                        if p.suffix in (".wav", ".mp3", ".vis") or p.name == "index.json")
    images = CONTENT / "images"
    if images.exists():
        files += sorted(p for p in images.rglob("*") if p.is_file())
    return files


def build(lang: str) -> dict:
    entries = [{"path": p.relative_to(CONTENT).as_posix(), "sha256": sha256(p), "bytes": p.stat().st_size}
               for p in pack_files(lang)]
    out = CONTENT / lang / "manifest.json"
    version = 1
    if out.exists():
        old = json.loads(out.read_text(encoding="utf-8"))
        version = old.get("version", 0) + (0 if old.get("files") == entries else 1)
    manifest = {"pack": f"{lang}-core", "version": version, "proto": PROTO, "files": entries, "requires": []}
    out.write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8", newline="\n")
    return manifest


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Write content pack manifests")
    ap.add_argument("--lang", nargs="+", default=["te", "hi", "kn"])
    args = ap.parse_args(argv)
    for lang in args.lang:
        m = build(lang)
        n_audio = sum(1 for f in m["files"] if f["path"].endswith((".wav", ".mp3")))
        n_vis = sum(1 for f in m["files"] if f["path"].endswith(".vis"))
        total = sum(f["bytes"] for f in m["files"])
        print(f"{m['pack']} v{m['version']}: {len(m['files'])} files, {total / 1024:.0f} KB "
              f"({n_audio} audio, {n_vis} viseme tracks)")
        if n_audio == 0:
            print(f"  note: no audio in {m['pack']} yet (run tts_build.py with the backend and a Sarvam key)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
