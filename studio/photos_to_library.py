"""Copies the checked real photos into the built library and writes one credits file.

  python studio/photos_to_library.py [--drop id1,id2,...]

- Removes the dropped ids from content/images/real (photo + preview), keeping a note in credits.
- Writes content/images/real/CREDITS.json: one entry per photo on disk (title, page, author,
  licence, licence url), from the last credit line for that id in credits-*.jsonl.
- Copies every photo to library/images/real/<id>.webp (the folder the server and CDN serve).
Fails if a photo on disk has no credit line.
"""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "content" / "images" / "real"
DST = ROOT / "library" / "images" / "real"


def main() -> None:
    drop = set()
    if "--drop" in sys.argv:
        drop = {d.strip() for d in sys.argv[sys.argv.index("--drop") + 1].split(",") if d.strip()}
    for pid in sorted(drop):
        for p in (SRC / f"{pid}.webp", SRC / ".preview" / f"{pid}.jpg"):
            if p.exists():
                p.unlink()
        print("dropped", pid)

    last: dict[str, dict] = {}
    for f in sorted(SRC.glob("credits-*.jsonl")):
        for line in f.read_text(encoding="utf-8").splitlines():
            try:
                j = json.loads(line)
            except ValueError:
                continue
            if "title" in j:  # a saved photo (skip lines carry no credit)
                last[j["id"]] = j

    photos = sorted(p.stem for p in SRC.glob("*.webp"))
    missing = [p for p in photos if p not in last]
    if missing:
        sys.exit(f"photos without a credit line: {missing}")
    credits = {pid: {k: last[pid][k] for k in ("title", "page", "author", "licence", "licenceUrl")} for pid in photos}
    (SRC / "CREDITS.json").write_text(json.dumps(credits, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")

    DST.mkdir(parents=True, exist_ok=True)
    for pid in photos:
        shutil.copy2(SRC / f"{pid}.webp", DST / f"{pid}.webp")
    print(f"{len(photos)} photos -> {DST.relative_to(ROOT)}; credits in {(SRC / 'CREDITS.json').relative_to(ROOT)}")


if __name__ == "__main__":
    main()
