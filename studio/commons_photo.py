"""Real photos for the library from Wikimedia Commons (free licences only).

  python studio/commons_photo.py search "red apple fruit"      # candidates with licence and description
  python studio/commons_photo.py get apple card "File:Red Apple.jpg" [batch]
  python studio/commons_photo.py skip apple "reason" [batch]

`get` downloads the Commons thumbnail, crops it to the picture size (card 1024x1024, scene/page 1920x1080),
saves content/images/real/<id>.webp and appends a credit line (title, page, author, licence) to
content/images/real/credits-<batch>.jsonl. Only CC0, public domain, CC BY and CC BY-SA are accepted.
Downloads go to a temp folder first; nothing from the network is executed.
"""
import html
import io
import json
import re
import sys
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "content" / "images" / "real"
API = "https://commons.wikimedia.org/w/api.php"
UA = "ChikuuLibraryFetcher/0.1 (educational app prototype)"
SIZES = {"card": (1024, 1024), "letter": (1024, 1024)}  # anything else: 1920x1080
OK_LICENCE = re.compile(r"^(CC0|Public domain|PD\b|PDM|CC BY(-SA)? \d(\.\d)?( \w+)?$)", re.I)


GAP = 2.5  # seconds between requests, shared by every helper process (several agents run at once)
_STAMP = OUT / ".last-request"


def _throttle() -> None:
    """Cross-process rate limit: one request per GAP seconds in total."""
    import msvcrt
    import time
    OUT.mkdir(parents=True, exist_ok=True)
    with open(_STAMP, "a+") as f:
        while True:
            try:
                f.seek(0)
                msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
                break
            except OSError:
                time.sleep(0.2)
        try:
            f.seek(0)
            try:
                last = float(f.read().strip() or 0)
            except ValueError:
                last = 0.0
            wait = last + GAP - time.time()
            if wait > 0:
                time.sleep(wait)
            f.seek(0)
            f.truncate()
            f.write(f"{time.time():.3f}")
            f.flush()
        finally:
            f.seek(0)
            msvcrt.locking(f.fileno(), msvcrt.LK_UNLCK, 1)


def _get(url: str) -> bytes:
    """GET with the shared rate limit; waits and retries on 429/503 (honours Retry-After)."""
    import time
    import urllib.error
    delay = 10.0
    for attempt in range(5):
        _throttle()
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code not in (429, 503) or attempt == 4:
                raise
            ra = e.headers.get("Retry-After")
            wait = float(ra) if ra and ra.isdigit() else delay
            print(f"(Commons busy: HTTP {e.code}, waiting {wait:.0f}s)", file=sys.stderr)
            time.sleep(min(wait, 120))
            delay *= 2
    raise RuntimeError("unreachable")


def _text(v: str) -> str:
    return html.unescape(re.sub(r"<[^>]+>", "", v or "")).strip()


def _info(params: dict) -> list[dict]:
    q = {
        "action": "query", "format": "json", "prop": "imageinfo",
        "iiprop": "url|extmetadata|mime|size", "iiurlwidth": "1920",
        "iiextmetadatafilter": "LicenseShortName|Artist|LicenseUrl|ImageDescription|Credit",
        **params,
    }
    d = json.loads(_get(API + "?" + urllib.parse.urlencode(q)))
    out = []
    for p in (d.get("query", {}).get("pages", {}) or {}).values():
        ii = (p.get("imageinfo") or [{}])[0]
        md = ii.get("extmetadata", {})
        lic = _text(md.get("LicenseShortName", {}).get("value", ""))
        out.append({
            "title": p.get("title", ""),
            "licence": lic,
            "free": bool(OK_LICENCE.match(lic)),
            "author": _text(md.get("Artist", {}).get("value", ""))[:120],
            "licenceUrl": md.get("LicenseUrl", {}).get("value", ""),
            "desc": _text(md.get("ImageDescription", {}).get("value", ""))[:200],
            "mime": ii.get("mime", ""),
            "w": ii.get("width", 0), "h": ii.get("height", 0),
            "thumb": ii.get("thumburl", ""),
            "page": ii.get("descriptionurl", ""),
        })
    return out


def search(query: str, limit: int = 8) -> None:
    rows = _info({"generator": "search", "gsrnamespace": "6", "gsrsearch": f"{query} filetype:bitmap", "gsrlimit": str(limit)})
    for r in rows:
        if r["mime"] not in ("image/jpeg", "image/png", "image/webp"):
            continue
        flag = "FREE" if r["free"] else "NOT-FREE"
        print(f'{flag} | {r["title"]} | {r["licence"]} | {r["w"]}x{r["h"]} | {r["desc"][:140]}')


def _crop(im: Image.Image, size: tuple[int, int]) -> Image.Image:
    tw, th = size
    w, h = im.size
    s = max(tw / w, th / h)
    im = im.resize((max(tw, round(w * s)), max(th, round(h * s))), Image.LANCZOS)
    w, h = im.size
    l, t = (w - tw) // 2, (h - th) // 2
    return im.crop((l, t, l + tw, t + th))


def _credit(batch: str, line: dict) -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / f"credits-{batch}.jsonl", "a", encoding="utf-8") as f:
        f.write(json.dumps(line, ensure_ascii=False) + "\n")


def get(pid: str, kind: str, title: str, batch: str = "0") -> None:
    rows = _info({"titles": title})
    if not rows or not rows[0]["thumb"]:
        sys.exit(f"no such file: {title}")
    r = rows[0]
    if not r["free"]:
        sys.exit(f"licence not allowed: {r['licence']!r} (need CC0, public domain, CC BY or CC BY-SA)")
    with tempfile.TemporaryDirectory() as tmp:
        raw = _get(r["thumb"])
        (Path(tmp) / "dl").write_bytes(raw)
        im = Image.open(io.BytesIO(raw)).convert("RGB")
    size = SIZES.get(kind, (1920, 1080))
    if min(im.size) < 400:
        sys.exit(f"too small: {im.size}")
    OUT.mkdir(parents=True, exist_ok=True)
    dest = OUT / f"{pid}.webp"
    out = _crop(im, size)
    out.save(dest, "WEBP", quality=82)
    prev = OUT / ".preview" / f"{pid}.jpg"  # small copy for checking by eye (cheap to open)
    prev.parent.mkdir(exist_ok=True)
    small = out.copy()
    small.thumbnail((384, 384))
    small.save(prev, "JPEG", quality=80)
    _credit(batch, {"id": pid, "title": r["title"], "page": r["page"], "author": r["author"],
                    "licence": r["licence"], "licenceUrl": r["licenceUrl"]})
    print(f"saved {dest.relative_to(ROOT)} ({size[0]}x{size[1]}) {r['licence']} by {r['author'][:60]}")
    print(f"preview: {prev}")


def skip(pid: str, reason: str, batch: str = "0") -> None:
    _credit(batch, {"id": pid, "skipped": reason})
    print(f"skipped {pid}: {reason}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    a = sys.argv[1:]
    if a and a[0] == "search" and len(a) >= 2:
        search(a[1])
    elif a and a[0] == "get" and len(a) >= 4:
        get(a[1], a[2], a[3], *(a[4:5]))
    elif a and a[0] == "skip" and len(a) >= 3:
        skip(a[1], a[2], *(a[3:4]))
    else:
        sys.exit(__doc__)
