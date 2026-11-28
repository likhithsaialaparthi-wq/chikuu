"""Draft Kannada (kn) lines for curriculum folders from their English (en) lines.

Uses the backend's POST /dev/translate (Sarvam mayura:v1, en-IN -> kn-IN). Every entry that has an English
line and no Kannada line gets one, inserted after its Hindi line:
  en/hi -> kn        q-en/q-hi -> q-kn        a-en/a-hi -> a-kn        TITLE-EN -> TITLE-KN
The file gets a first-line comment saying the Kannada is a machine draft that needs a native speaker.
Translations are cached in studio/kn_translate_cache.json (by English text), so a re-run costs nothing for
text already translated. accept-kn lists are not drafted (they need a person or the matcher's keys).

Run (a backend with /dev/translate must be running):
  python studio/kn_draft.py --env <server/.env> --backend http://127.0.0.1:8798 --folder vocab-fruits --limit 20 --out-dir <scratch>
  python studio/kn_draft.py --env <server/.env> --backend ... --all            (the bulk run: costs Sarvam credits)
  --dry-run counts what would be translated, without calling the backend.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CUR = ROOT / "content" / "curriculum"
CACHE = Path(__file__).resolve().parent / "kn_translate_cache.json"
DRAFT_NOTE = "# KN: Kannada lines are a machine draft (Sarvam mayura from English). A native Kannada speaker must review them."
ENTRY = re.compile(r"^(SAY|ITEM|ASK|KIND|PAGE|CHILD-ASKS)\s+\S+")
FIELD = re.compile(r"^(\s+)([a-z][a-z0-9-]*):\s?(.*)$")
PAIRS = [("en", "kn", "hi"), ("q-en", "q-kn", "q-hi"), ("a-en", "a-kn", "a-hi")]


def read_token(env: Path) -> str:
    for line in env.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("CHIKUU_DEV_TOKEN="):
            tok = line.split("=", 1)[1].strip().strip('"')
            if tok:
                return tok
    raise SystemExit(f"no CHIKUU_DEV_TOKEN in {env}")


class Translator:
    def __init__(self, backend: str, token: str | None, mode: str, limit: int | None, dry: bool):
        self.backend, self.token, self.mode, self.limit, self.dry = backend, token, mode, limit, dry
        self.cache = json.loads(CACHE.read_text(encoding="utf-8")) if CACHE.exists() else {}
        self.calls = self.hits = self.skipped = 0

    def __call__(self, text: str) -> str | None:
        key = f"{self.mode}|{text}"
        if key in self.cache:
            self.hits += 1
            return self.cache[key]
        if self.dry or (self.limit is not None and self.calls >= self.limit):
            self.skipped += 1
            return None
        body = json.dumps({"input": text[:1000], "from": "en-IN", "to": "kn-IN", "mode": self.mode},
                          ensure_ascii=False).encode("utf-8")
        for attempt in range(4):
            req = urllib.request.Request(self.backend + "/dev/translate", data=body, method="POST", headers={
                "content-type": "application/json", "authorization": f"Bearer {self.token}"})
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    out = json.loads(r.read().decode("utf-8"))["text"].strip()
                break
            except urllib.error.HTTPError as e:
                if e.code in (429, 500, 502, 503, 504) and attempt < 3:
                    time.sleep(2 ** attempt)
                    continue
                raise RuntimeError(f"HTTP {e.code}: {e.read()[:200].decode('utf-8', 'replace')}") from None
        self.calls += 1
        self.cache[key] = out
        if self.calls % 10 == 0:
            self.save()
        return out

    def save(self):
        CACHE.write_text(json.dumps(self.cache, ensure_ascii=False, indent=0, sort_keys=True) + "\n",
                         encoding="utf-8", newline="\n")


def draft_file(text: str, tr: Translator) -> tuple[str, int]:
    lines = text.splitlines()
    out, added, i = [], 0, 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r"^(\s*)TITLE-EN:\s*(.+)$", line)
        if m and not any(re.match(r"^\s*TITLE-KN:", l) for l in lines[i:i + 4]):
            out.append(line)
            # keep TITLE-TE / TITLE-HI right after TITLE-EN, then add TITLE-KN
            j = i + 1
            while j < len(lines) and re.match(r"^\s*TITLE-(TE|HI):", lines[j]):
                out.append(lines[j])
                j += 1
            kn = tr(m.group(2).strip())
            if kn:
                out.append(f"{m.group(1)}TITLE-KN: {kn}")
                added += 1
            i = j
            continue
        if ENTRY.match(line):
            j = i + 1
            while j < len(lines) and FIELD.match(lines[j]):
                j += 1
            block = lines[i + 1:j]
            fields = {}
            for k, l in enumerate(block):
                f = FIELD.match(l)
                fields[f.group(2)] = (k, f.group(1), f.group(3))
            inserts = {}
            for src, dst, after in PAIRS:
                if src in fields and dst not in fields and fields[src][2]:
                    kn = tr(fields[src][2])
                    if kn:
                        pos = fields[after][0] if after in fields else fields[src][0]
                        inserts.setdefault(pos, []).append(f"{fields[src][1]}{dst}: {kn}")
                        added += 1
            out.append(line)
            for k, l in enumerate(block):
                out.append(l)
                out.extend(inserts.get(k, []))
            i = j
            continue
        out.append(line)
        i += 1
    if added and (not out or out[0] != DRAFT_NOTE):
        out.insert(0, DRAFT_NOTE)
    return "\n".join(out) + "\n", added


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Draft Kannada lines in curriculum folders")
    ap.add_argument("--folder", action="append", default=[])
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--backend", default="http://127.0.0.1:8798")
    ap.add_argument("--env", type=Path, help="server .env holding CHIKUU_DEV_TOKEN (never printed)")
    ap.add_argument("--mode", default="formal")
    ap.add_argument("--limit", type=int, help="stop calling the backend after this many translations")
    ap.add_argument("--out-dir", type=Path, help="write results here instead of in place")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args(argv)
    folders = sorted(p.name for p in CUR.iterdir() if p.is_dir()) if args.all else args.folder
    if not folders:
        raise SystemExit("give --folder NAME or --all")
    token = None if args.dry_run else read_token(args.env)
    tr = Translator(args.backend.rstrip("/"), token, args.mode, args.limit, args.dry_run)
    total = 0
    try:
        for name in folders:
            src = CUR / name / "curriculum.txt"
            new, added = draft_file(src.read_text(encoding="utf-8"), tr)
            total += added
            dst = (args.out_dir / name / "curriculum.txt") if args.out_dir else src
            if added and not args.dry_run:
                dst.parent.mkdir(parents=True, exist_ok=True)
                dst.write_text(new, encoding="utf-8", newline="\n")
            print(f"{name}: {added} Kannada lines added")
    finally:
        if not args.dry_run:
            tr.save()
    print(f"translated {tr.calls} new, {tr.hits} from cache, {tr.skipped} left for later; {total} lines added")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
