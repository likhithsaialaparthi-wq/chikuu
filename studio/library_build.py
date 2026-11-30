"""Build the content library the phone downloads: library/manifest.json and library/packs/*.json.

Format: content/LIBRARY-API.md. The library folder is plain static files, so the same folder can be
served by server/ (GET /library/...) or uploaded unchanged to S3 behind a CDN.

  manifest.json             the one start file: every topic with its filter tags, pack url, sha256, size
  packs/core-<h>.json       words.json, categories.json and every <lang>/lines.json
  packs/<topic>-<h>.json    one curriculum folder: header, blocks (lessons, stories, reviews), entries,
                            story CONTEXT, and the pictures it needs.
                            Text, pictures and screen data only: audio is a separate interface.

<h> is the first 12 hex digits of the pack's sha256, so a pack url never changes meaning (cache forever).
Same input gives the same bytes. Runs studio/curriculum_check.py first (without letting it rewrite
INDEX.txt / IMAGES-ALL.txt) and stops with exit 1 if it finds any problem.

Run:  python studio/library_build.py [--out DIR] [--quiet]
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import io
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import curriculum_check as cc  # noqa: E402

ROOT = cc.ROOT
CONTENT = ROOT / "content"
CUR = cc.CUR
DEFAULT_OUT = ROOT / "library"

FORMAT = 1        # pack and manifest format; bumped only for changes old apps cannot read
MIN_APP = 1       # lowest app library-reader version that can use this library
LANGS = ["en", "te", "hi", "kn"]
SPOKEN = ("SAY", "ITEM", "ASK", "KIND", "PAGE")
AUDIO_FIELDS = {"sound"}  # entry fields that point at audio assets: left out of packs
IMAGE_URLS = {"graphic": "images/graphic/{id}.webp", "real": "images/real/{id}.webp"}


class BuildError(Exception):
    pass


# ---------- validation ----------

def run_check() -> tuple[int, str]:
    """curriculum_check.main(--quiet) with its two report files left untouched. Returns (exit code, output)."""
    real_write = Path.write_text

    def write_text(self, *a, **k):
        if Path(self).resolve().parent == CUR.resolve():
            return len(a[0]) if a else 0
        return real_write(self, *a, **k)

    out = io.StringIO()
    with mock.patch.object(Path, "write_text", write_text), contextlib.redirect_stdout(out):
        code = cc.main(["--quiet"])
    return code, out.getvalue()


# ---------- parsing (entries come from curriculum_check; this adds blocks, stories and notes) ----------

def _blocks(path: Path) -> tuple[list[str], list[dict], dict[int, int]]:
    """Teacher notes, block list and {line number: block index} for every line inside a block."""
    notes, blocks, where = [], [], {}
    in_notes, context_of = False, None
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if line.startswith("#"):
            continue
        if line.startswith("== "):
            in_notes, context_of = False, None
            m = re.match(r"^== STORY:\s*(\S+)\s*==\s*$", line)
            if m:
                blocks.append({"type": "story", "id": m.group(1), "title": {}, "entries": []})
                continue
            m = re.match(r"^== (LESSON) ([0-9]+)\s*:?\s*(.*?)\s*==\s*$", line) or \
                re.match(r"^== (REVIEW|BLOCK)\b\s*:?\s*(.*?)\s*==\s*$", line)
            if m and m.group(1) == "LESSON":
                blocks.append({"type": "lesson", "n": int(m.group(2)), "title": m.group(3), "entries": []})
            elif m:
                blocks.append({"type": m.group(1).lower(), "title": m.group(2), "entries": []})
            continue
        if not blocks:  # header
            if re.match(r"^TEACHER NOTES:\s*$", line):
                in_notes = True
            elif in_notes and line[:1].isspace() and line.strip():
                notes.append(re.sub(r"^-\s*", "", line.strip()))
            elif line.strip():
                in_notes = False
            continue
        where[n] = len(blocks) - 1
        b = blocks[-1]
        if not line.strip():
            context_of = None
            continue
        if b["type"] == "story":
            m = re.match(r"^([A-Z][A-Z-]*):\s*(.*)$", line)
            if m and not cc.ENTRY.match(line):
                key, val = m.group(1), m.group(2).strip()
                context_of = None
                if key.startswith("TITLE-"):
                    b["title"][key[6:].lower()] = val
                elif key == "AGES":
                    b["ages"] = _ages(val)
                elif key in ("VALUE", "SOURCE"):
                    b[key.lower()] = val
                elif key == "CONTEXT":
                    b["context"] = val
                    context_of = b
                continue
            if context_of is not None and line[:1].isspace() and not cc.FIELD.match(line):
                context_of["context"] = (context_of["context"] + " " + line.strip()).strip()
                continue
        if cc.ENTRY.match(line):
            context_of = None
    return notes, blocks, where


def _ages(s: str) -> list[int]:
    m = re.match(r"^(\d)-(\d)$", s.strip())
    if not m:
        raise BuildError(f"AGES '{s}' must look like 4-6")
    return [int(m.group(1)), int(m.group(2))]


def _split(s: str) -> list[str]:
    return [p.strip() for p in s.split(",") if p.strip()]


def _entry(e: dict) -> dict:
    out: dict = {"kind": e["kind"], "id": e["id"]}
    if e["act"]:
        out["activity"] = e["act"]
    for key, val in e["f"].items():
        m = re.match(r"^(q|a|accept)-([a-z]{2})$", key)
        if key in LANGS:
            out.setdefault("text", {})[key] = val
        elif m and m.group(1) == "accept":
            out.setdefault("accept", {})[m.group(2)] = _split(val)
        elif m:
            out.setdefault(m.group(1), {})[m.group(2)] = val
        elif key == "options":
            out["options"] = _split(val)
        elif key in AUDIO_FIELDS:
            continue  # audio is a separate interface (content/LIBRARY-API.md)
        else:  # answer, image, ideas, and any new field kept as plain text
            out[key] = val
    return out


def _languages(title: dict, entries: list[dict]) -> list[str]:
    """Languages in which the whole topic can be played: every spoken line present (the title is parent-side, English)."""
    langs = []
    for lg in LANGS:
        ok = True
        for e in entries:
            if e["kind"] == "CHILD-ASKS":
                ok = ok and bool(e["f"].get(f"q-{lg}")) and bool(e["f"].get(f"a-{lg}"))
            else:
                ok = ok and bool(e["f"].get(lg))
        if ok:
            langs.append(lg)
    return langs


# ---------- friends: names in text become {id} tokens (content/characters.json, LIBRARY-API.md section 6) ----------

LETTERS = {"en": "A-Za-z", "te": "\u0C00-\u0C7F", "hi": "\u0900-\u0963\u0966-\u097F", "kn": "\u0C80-\u0CFF"}  # danda U+0964/5 is punctuation


class Friends:
    """Replaces a registered friend's name with {id}, only where it surely means the friend.

    A te/hi/kn line is touched only when its English twin (text.en, q.en or a.en) names the friend, so
    'వెన్నెల' (moonlight) or 'సూర్య భగవానుడు' (the Sun god) stay as they are. A match must be a whole word,
    optionally followed by one listed case suffix ('సూర్యకి' -> '{surya}కి'). It is left as plain text when
    it sits inside a not_friend_phrases phrase, or is next to a deity word (deity_adjacent: 'Sun God, Surya',
    'Lord Surya', 'Surya Dev', 'సూర్య భగవాన...'): that is the Sun, not the friend.
    """

    def __init__(self, registry: dict):
        self.registry = registry
        self.ids = [f["id"] for f in registry["friends"]]
        self.rx: dict[tuple[str, str], re.Pattern] = {}
        self.phrases = registry.get("not_friend_phrases", {})
        self.before: dict[str, re.Pattern] = {}
        self.after: dict[str, re.Pattern] = {}
        for lg, adj in registry.get("deity_adjacent", {}).items():
            letters = LETTERS[lg]
            bound_l = f"(?<![{letters}])" if lg == "en" else ""
            bound_r = f"(?![{letters}])" if lg == "en" else ""
            alt = lambda ws: "|".join(re.escape(w) for w in sorted(ws, key=len, reverse=True))
            if adj.get("before"):
                self.before[lg] = re.compile(rf"{bound_l}(?:{alt(adj['before'])})[\s,]*$")
            if adj.get("after"):
                self.after[lg] = re.compile(rf"^[\s,]*(?:{alt(adj['after'])}){bound_r}")
        suffixes = registry.get("suffixes", {})
        for f in registry["friends"]:
            # The curriculum text names a friend by source_names (its old name after a rename), else by names.
            for lg, name in (f.get("source_names") or f["names"]).items():
                letters = LETTERS[lg]
                suf = "|".join(re.escape(x) for x in sorted(suffixes.get(lg, []), key=len, reverse=True))
                self.rx[(f["id"], lg)] = re.compile(
                    f"(?<![{letters}]){re.escape(name)}(?=(?:{suf})?(?![{letters}]))" if suf else
                    f"(?<![{letters}]){re.escape(name)}(?![{letters}])")

    def is_deity(self, text: str, m: re.Match, lg: str) -> bool:
        for ph in self.phrases.get(lg, []):
            i = text.find(ph)
            while i >= 0:
                if i <= m.start() and m.end() <= i + len(ph):
                    return True
                i = text.find(ph, i + 1)
        b, a = self.before.get(lg), self.after.get(lg)
        return bool(b and b.search(text[:m.start()])) or bool(a and a.search(text[m.end():]))

    def names_in(self, text: str, lg: str = "en") -> list[str]:
        return [i for i in self.ids if (i, lg) in self.rx
                and any(not self.is_deity(text, m, lg) for m in self.rx[(i, lg)].finditer(text or ""))]

    def sub(self, text: str, lg: str, ids: list[str]) -> str:
        for i in ids:
            if (i, lg) in self.rx:
                text = self.rx[(i, lg)].sub(
                    lambda m, i=i: m.group(0) if self.is_deity(text, m, lg) else "{" + i + "}", text)
        return text

    def lang_map(self, m: dict) -> dict:
        """A {lang: text} map gated by its English text (a one-language map, from a LANG topic, by its own text)."""
        src = "en" if "en" in m or len(m) != 1 else next(iter(m))
        ids = self.names_in(m.get(src, ""), src)
        return {lg: self.sub(t, lg, ids) for lg, t in m.items()} if ids else m

    def entry(self, e: dict) -> dict:
        for key in ("text", "q", "a"):
            if key in e:
                e[key] = self.lang_map(e[key])
        return e

    def en(self, text: str) -> str:
        return self.sub(text, "en", self.names_in(text))

    def line(self, line: dict, lg: str) -> dict:
        """A core lines.json line: tokenized when a friend speaks it (role is a friend id)."""
        if line.get("role") in self.ids and isinstance(line.get("text"), str):
            line = {**line, "text": self.sub(line["text"], lg, self.ids)}
        return line

    def render(self, text: str, lg: str, source: bool = False) -> str:
        """What the app does: {id} -> names[lg]. source=True gives back the curriculum's own wording (source_names)."""
        for f in self.registry["friends"]:
            names = (f.get("source_names") or f["names"]) if source else f["names"]
            text = text.replace("{" + f["id"] + "}", names.get(lg) or names["en"])
        return text


def load_friends() -> Friends:
    reg = json.loads((CONTENT / "characters.json").read_text(encoding="utf-8"))
    for f in reg["friends"]:
        if not re.fullmatch(r"[a-z][a-z0-9]*", f["id"]) or f["id"] in RESERVED_TOKENS:
            raise BuildError(f"characters.json: friend id '{f['id']}' must be lowercase letters and not {RESERVED_TOKENS}")
        if f.get("gender") not in ("m", "f") or not all(f["names"].get(lg) for lg in ("en", "te", "hi")):
            raise BuildError(f"characters.json: friend '{f['id']}' needs gender m/f and names en, te, hi")
        check_voice(f)
    known = {s["id"] for lst in load_voice_catalog()["speakers"].values() for s in lst}
    for f in reg["friends"]:
        for lg, spk in f["voice"]["speakers"].items():
            if spk not in known:
                raise BuildError(f"characters.json: friend '{f['id']}' voice speakers.{lg} '{spk}' is not in content/voices.json")
    return Friends(reg)


def load_voice_catalog() -> dict:
    """content/voices.json: the Sarvam speakers a parent can pick for a friend (LIBRARY-API.md section 10)."""
    cat = json.loads((CONTENT / "voices.json").read_text(encoding="utf-8"))
    for lg, lst in cat["speakers"].items():
        if lg not in LANGS or not lst:
            raise BuildError(f"voices.json: speakers.{lg}: unknown language or empty list")
        for s in lst:
            if not re.fullmatch(r"[a-z0-9_]+", s.get("id", "")) or not s.get("label") or not isinstance(s.get("suggested"), bool):
                raise BuildError(f"voices.json: speakers.{lg}: bad entry {s!r} (needs id, label, suggested)")
    if set(cat.get("sample", {})) < set(cat["speakers"]) or any("{name}" not in x for x in cat["sample"].values()):
        raise BuildError("voices.json: sample needs a sentence with {name} for every language")
    return cat


# Sarvam bulbul limits (docs.sarvam.ai, checked 29 Nov) for the voice settings in characters.json (LIBRARY-API.md section 9).
VOICE_RANGES = {"pitch": (-0.5, 0.5), "pace": (0.5, 2.0), "loudness": (0.1, 2.5)}


def check_voice(f: dict) -> None:
    v = f.get("voice")
    where = f"characters.json: friend '{f['id']}' voice"
    if not isinstance(v, dict) or not isinstance(v.get("speakers"), dict) or not v["speakers"]:
        raise BuildError(f"{where}: needs speakers {{lang: Sarvam speaker id}}, pitch, pace, loudness")
    for lg, spk in v["speakers"].items():
        if lg not in LANGS or not isinstance(spk, str) or not re.fullmatch(r"[a-z0-9_]+", spk):
            raise BuildError(f"{where}: speakers.{lg} must be a language in {LANGS} with a speaker id like kavitha_te_conversation")
    for k, (lo, hi) in VOICE_RANGES.items():
        x = v.get(k)
        if isinstance(x, bool) or not isinstance(x, (int, float)) or not lo <= x <= hi:
            raise BuildError(f"{where}: {k} must be a number from {lo} to {hi} (Sarvam's limit), got {x!r}")


RESERVED_TOKENS = {"word", "w", "learned", "practice"}  # placeholders the app already fills


def topic_pack(folder: Path, acts: set[str], friends: Friends) -> tuple[dict, dict]:
    """(pack, manifest tags) for one curriculum folder."""
    errs: list[str] = []
    header, entries, _ = cc.parse_curriculum(folder / "curriculum.txt", acts, errs)
    images = cc.parse_assets(folder / "assets.txt", errs)
    if errs:
        raise BuildError("; ".join(errs))
    notes, blocks, where = _blocks(folder / "curriculum.txt")
    for e in entries:
        if e["line"] not in where:
            raise BuildError(f"{folder.name}:{e['line']}: entry outside a block")
        blocks[where[e["line"]]]["entries"].append(friends.entry(_entry(e)))

    title = {lg: header[f"TITLE-{lg.upper()}"] for lg in LANGS if header.get(f"TITLE-{lg.upper()}")}
    for key in ("AREA", "DAY"):
        if len(header[key].split()) != 1:
            raise BuildError(f"{folder.name}: {key} must be one value, got '{header[key]}'")
    tags = {
        "id": header["ID"],
        "title": title,
        "ages": _ages(header["AGES"]),
        "area": header["AREA"],
        "months": header["MONTHS"].split(),
        "day": header["DAY"],
        "tradition": header["TRADITION"].split(),
        "region": header["REGION"].split(),
        "languages": _languages(title, entries),
    }
    host = header.get("HOST", "").strip()
    if host:  # optional: the one friend who voices this whole topic (a friend id from characters.json)
        if host not in friends.ids:
            raise BuildError(f"{folder.name}: HOST '{host}' is not a friend id in characters.json")
        tags["host"] = host
    one = header.get("LANG", "").strip()
    if one:  # optional: a one-language topic (its own rhymes, letters, riddles), played only in that language
        if one not in LANGS:
            raise BuildError(f"{folder.name}: LANG '{one}' is not one of {LANGS}")
        tags["lang"] = one
    pack = {
        "format": FORMAT,
        **tags,
        "goal": header["GOAL"],  # adult/model notes keep plain names: "Surya" there can mean the Sun God
        "activities": header["ACTIVITIES"].split(),
        "teacherNotes": notes,
        "blocks": blocks,
        "images": {iid: {"kind": d["kind"], "graphic": d["graphic"] == "yes", "real": d["real"] == "yes",
                         "shows": d["shows"]} for iid, d in images.items()},
    }
    tags["counts"] = {
        "lessons": sum(b["type"] == "lesson" for b in blocks),
        "stories": sum(b["type"] == "story" for b in blocks),
        "entries": len(entries),
        "images": len(images),
    }
    return pack, tags


def core_pack(friends: Friends) -> dict:
    lines = {}
    for p in sorted(CONTENT.glob("*/lines.json")):
        doc = json.loads(p.read_text(encoding="utf-8"))
        lg = p.parent.name
        if isinstance(doc, dict) and isinstance(doc.get("lines"), list):
            doc = {**doc, "lines": [friends.line(x, lg) for x in doc["lines"]]}
        lines[lg] = drop_audio(doc)
    return {
        "format": FORMAT,
        "words": drop_audio(json.loads((CONTENT / "words.json").read_text(encoding="utf-8"))),
        "categories": json.loads((CONTENT / "categories.json").read_text(encoding="utf-8")),
        "lines": lines,
        "characters": friends.registry,
        "voices": load_voice_catalog(),
    }



def drop_audio(obj):
    """Remove every "audio" key (audio is a separate interface; content/LIBRARY-API.md)."""
    if isinstance(obj, dict):
        return {k: drop_audio(v) for k, v in obj.items() if k != "audio"}
    if isinstance(obj, list):
        return [drop_audio(v) for v in obj]
    return obj

# ---------- output ----------

def dump(obj, indent=None) -> bytes:
    """Deterministic UTF-8 JSON: sorted keys, no spaces (packs) or one-space indent (manifest), LF end."""
    seps = (",", ":") if indent is None else (",", ": ")
    return (json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=seps, indent=indent) + "\n").encode()


def last_commit_dates() -> dict[str, str]:
    """{folder: YYYY-MM-DD of the last commit touching content/curriculum/<folder>}; {} without git."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    try:
        out = subprocess.run(["git", "log", "--format=@%cs", "--name-only", "--", "content/curriculum"],
                             cwd=ROOT, env=env, capture_output=True, text=True, encoding="utf-8", check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return {}
    dates, day = {}, ""
    for line in out.splitlines():
        if line.startswith("@"):
            day = line[1:]
        elif line.startswith("content/curriculum/") and line.count("/") >= 3:
            dates.setdefault(line.split("/")[2], day)
    return dates


def build(out_dir: Path = DEFAULT_OUT, check: bool = True) -> dict:
    """Builds the library into out_dir and returns the manifest. Raises BuildError on any problem."""
    if check:
        code, report = run_check()
        if code != 0:
            raise BuildError("curriculum_check.py failed:\n" + report)
    acts = cc.activity_ids()
    dates = last_commit_dates()
    files: dict[str, bytes] = {}

    def add(name: str, obj) -> dict:
        data = dump(obj)
        sha = hashlib.sha256(data).hexdigest()
        url = f"packs/{name}-{sha[:12]}.json"
        files[url] = data
        return {"url": url, "sha256": sha, "size": len(data)}

    friends = load_friends()
    core = add("core", core_pack(friends))
    topics = []
    for folder in sorted(p for p in CUR.iterdir() if p.is_dir()):
        pack, tags = topic_pack(folder, acts, friends)
        topics.append({**tags, **add(folder.name, pack), "updated": dates.get(folder.name, "")})
    version = hashlib.sha256("".join(f"{t['id']} {t['sha256']}\n" for t in topics)
                             .encode() + core["sha256"].encode()).hexdigest()[:16]
    manifest = {
        "format": FORMAT,
        "minApp": MIN_APP,
        "library": version,
        "languages": LANGS,
        "images": IMAGE_URLS,
        "core": core,
        "topics": topics,
        "areas": json.loads((ROOT / "content" / "areas.json").read_text(encoding="utf-8"))["areas"],
        "audio": None,  # reserved for the separate audio interface; apps ignore it until minApp says otherwise
    }

    packs = out_dir / "packs"
    packs.mkdir(parents=True, exist_ok=True)
    for url, data in files.items():
        p = out_dir / url
        if not p.exists() or p.read_bytes() != data:
            p.write_bytes(data)
    tmp = out_dir / "manifest.json.tmp"
    tmp.write_bytes(dump(manifest, indent=1))
    os.replace(tmp, out_dir / "manifest.json")  # manifest last: it never points at a pack not yet written
    for p in packs.glob("*.json"):  # packs the new manifest no longer lists
        if f"packs/{p.name}" not in files:
            p.unlink()
    return manifest


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--quiet", action="store_true")
    a = ap.parse_args(argv)
    try:
        m = build(a.out)
    except BuildError as e:
        print("FAIL:", e)
        return 1
    if not a.quiet:
        size = m["core"]["size"] + sum(t["size"] for t in m["topics"])
        print(f"library {m['library']}: {len(m['topics'])} topics + core, {size // 1024} KB -> {a.out}")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
