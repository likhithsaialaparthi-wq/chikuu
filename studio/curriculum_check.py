"""Check every curriculum folder in content/curriculum and write INDEX.txt and IMAGES-ALL.txt.

Format: content/curriculum/README.txt. Fails (exit 1) on:
  missing files or header fields, an entry without en/te/hi (or, in a LANG folder, without that one language,
  or with another language), Telugu text without Telugu letters or Hindi
  without Devanagari, unknown activity ids, an image used but not listed in assets.txt, a story id used in
  two places, or a banned feedback word (studio/keys_and_collisions.py rules) in what a friend says.

Run:  python studio/curriculum_check.py [--quiet]
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from keys_and_collisions import banned_hits  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
CUR = ROOT / "content" / "curriculum"

HEADER = ["ID", "TITLE-EN", "AGES", "AREA", "MONTHS", "DAY", "TRADITION",
          "REGION", "GOAL", "ACTIVITIES"]
AREAS = {a["id"] for a in __import__("json").loads((ROOT / "content" / "areas.json").read_text(encoding="utf-8"))["areas"]}
MONTHS = {"jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec", "all"}
DAYS = {"mon", "tue", "wed", "thu", "fri", "sat", "sun", "any"}
TRADITIONS = {"all", "hindu", "muslim", "christian", "sikh", "buddhist", "jain"}
REGIONS = {"all", "telangana", "andhra", "north"}
TRILINGUAL = {"SAY", "ITEM", "ASK", "KIND", "PAGE"}
CHILD_ASKS = ["q-en", "q-te", "q-hi", "a-en", "a-te", "a-hi"]
ONE_LANGS = ["en", "te", "hi", "kn"]  # LANG header: a language-specific topic (its own rhymes, letters, riddles)
LANG_FIELD = re.compile(r"^(?:(?:q|a|accept)-)?(en|te|hi|kn)$")
TE = re.compile(r"[ఀ-౿]")
HI = re.compile(r"[ऀ-ॿ]")
KN = re.compile(r"[ಀ-೿]")  # Kannada is optional: checked only where a kn line exists
SCRIPTS = {"te": TE, "hi": HI, "kn": KN}
ENTRY = re.compile(r"^(SAY|ITEM|ASK|KIND|PAGE|CHILD-ASKS)\s+(\S+)(?:\s+\[([a-z0-9-]+)\])?\s*$")
FIELD = re.compile(r"^\s+([a-z][a-z0-9-]*):\s?(.*)$")


def friend_ids() -> set[str]:
    p = ROOT / "content" / "characters.json"
    if not p.exists():
        return set()
    import json
    return {f["id"] for f in json.loads(p.read_text(encoding="utf-8")).get("friends", [])}


def activity_ids() -> set[str]:
    ids = set()
    for line in (CUR / "ACTIVITIES.txt").read_text(encoding="utf-8").splitlines():
        m = re.match(r"^([a-z][a-z0-9-]+)\s{2,}", line)
        if m:
            ids.add(m.group(1))
    return ids


def parse_assets(path: Path, errs: list[str]) -> dict[str, dict]:
    images, cur = {}, None
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        m = re.match(r"^(IMAGE|RECORD|SOUND)\s+(\S+)\s*$", line)
        if m:
            cur = {"type": m.group(1), "line": n} if m.group(1) == "IMAGE" else None
            if cur is not None:
                if m.group(2) in images:
                    errs.append(f"{path}:{n}: image '{m.group(2)}' listed twice")
                images[m.group(2)] = cur
            continue
        f = FIELD.match(line)
        if f and cur is not None:
            cur[f.group(1)] = f.group(2).strip()
    for iid, d in images.items():
        for k in ("kind", "graphic", "real", "shows"):
            if not d.get(k):
                errs.append(f"{path}:{d['line']}: image '{iid}' has no {k}")
        if d.get("kind") and d["kind"] not in ("card", "scene", "page", "letter"):
            errs.append(f"{path}:{d['line']}: image '{iid}' kind '{d['kind']}' unknown")
    return images


def parse_curriculum(path: Path, acts: set[str], errs: list[str]):
    header, entries, stories, cur = {}, [], [], None
    in_header = True
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if line.startswith("#") or not line.strip():
            continue
        if line.startswith("== "):
            in_header = False
            cur = None
            m = re.match(r"^== STORY:\s*(\S+)\s*==\s*$", line)
            if m:
                stories.append((m.group(1), n))
            elif not re.match(r"^== (LESSON [0-9]+|REVIEW|BLOCK)\b.*==\s*$", line):
                errs.append(f"{path}:{n}: unknown block line: {line.strip()}")
            continue
        if in_header:
            m = re.match(r"^([A-Z-]+):\s*(.*)$", line)
            if m:
                header[m.group(1)] = m.group(2).strip()
            continue
        m = ENTRY.match(line)
        if m:
            cur = {"kind": m.group(1), "id": m.group(2), "act": m.group(3), "line": n, "f": {}}
            entries.append(cur)
            continue
        f = FIELD.match(line)
        if f and cur is not None:
            cur["f"][f.group(1)] = f.group(2).strip()
        # other lines (story TITLE-EN:, AGES:, CONTEXT text...) are free text inside a block
    for k in HEADER:
        if not header.get(k):
            errs.append(f"{path}: header {k} missing")
    for k in ("TITLE-TE", "TITLE-HI", "TITLE-KN"):
        if k in header:
            errs.append(f"{path}: header {k}: the topic title is for parents, English only (TITLE-EN)")
    if header.get("ID") and header["ID"] != path.parent.name:
        errs.append(f"{path}: ID '{header['ID']}' differs from folder name '{path.parent.name}'")
    ages = header.get("AGES", "")
    am = re.match(r"^(\d)-(\d)$", ages)
    if ages and not (am and 3 <= int(am.group(1)) <= int(am.group(2)) <= 8):
        errs.append(f"{path}: AGES '{ages}' must look like 4-6, within 3-8")
    checks = (("AREA", AREAS), ("DAY", DAYS), ("TRADITION", TRADITIONS), ("REGION", REGIONS))
    for key, allowed in checks:
        for v in header.get(key, "").split():
            if v not in allowed:
                errs.append(f"{path}: {key} '{v}' not one of {sorted(allowed)}")
    host = header.get("HOST", "")
    if host and host not in friend_ids():
        errs.append(f"{path}: HOST '{host}' is not a friend id in content/characters.json")
    for v in header.get("MONTHS", "").split():
        if v not in MONTHS:
            errs.append(f"{path}: MONTHS '{v}' unknown")
    for v in header.get("ACTIVITIES", "").split():
        if v not in acts:
            errs.append(f"{path}: activity '{v}' is not in ACTIVITIES.txt")
    one = header.get("LANG", "")
    if one and one not in ONE_LANGS:
        errs.append(f"{path}: LANG '{one}' not one of {ONE_LANGS}")
        one = ""
    seen = set()
    for e in entries:
        where = f"{path}:{e['line']}: {e['kind']} {e['id']}"
        key = (e["kind"], e["id"])
        if key in seen and e["kind"] != "PAGE":
            errs.append(f"{where}: id used twice in this file")
        seen.add(key)
        if one:  # LANG folder: only that language, nothing else
            langs = [f"q-{one}", f"a-{one}"] if e["kind"] == "CHILD-ASKS" else [one]
            other = [k for k in e["f"] if LANG_FIELD.match(k) and LANG_FIELD.match(k).group(1) != one]
            if other:
                errs.append(f"{where}: LANG is {one}, so drop {', '.join(other)}")
        else:
            langs = CHILD_ASKS if e["kind"] == "CHILD-ASKS" else ["en", "te", "hi"]
        for lg in langs:
            if not e["f"].get(lg):
                errs.append(f"{where}: no {lg}")
        for lg, rx, name in (("te", TE, "Telugu"), ("hi", HI, "Devanagari"), ("kn", KN, "Kannada")):
            for k in (lg, f"q-{lg}", f"a-{lg}"):
                if e["f"].get(k) and not rx.search(e["f"][k]):
                    errs.append(f"{where}: {k} has no {name} letters")
                if e["f"].get(k) and any(o.search(e["f"][k]) for olg, o in SCRIPTS.items() if olg != lg):
                    errs.append(f"{where}: {k} mixes in letters of another Indian script")
        if e["act"] and e["act"] not in acts:
            errs.append(f"{where}: activity '{e['act']}' is not in ACTIVITIES.txt")
    return header, entries, stories


def main(argv=None) -> int:
    quiet = "--quiet" in (argv or sys.argv[1:])
    acts = activity_ids()
    errs: list[str] = []
    warns: list[str] = []
    folders = sorted(p for p in CUR.iterdir() if p.is_dir())
    index, all_images, story_home = [], {}, {}
    n_entries = 0
    for d in folders:
        cpath, apath = d / "curriculum.txt", d / "assets.txt"
        cpath, apath = cpath.relative_to(ROOT), apath.relative_to(ROOT)
        if not (ROOT / cpath).exists() or not (ROOT / apath).exists():
            errs.append(f"{d.name}: needs curriculum.txt and assets.txt")
            continue
        images = parse_assets(ROOT / apath, errs)
        header, entries, stories = parse_curriculum(ROOT / cpath, acts, errs)
        n_entries += len(entries)
        used = set()
        for e in entries:
            img = e["f"].get("image")
            if img:
                used.add(img)
                if img not in images:
                    errs.append(f"{cpath}:{e['line']}: image '{img}' not in assets.txt")
        for iid in images:
            if iid not in used:
                warns.append(f"{d.name}: image '{iid}' listed but not used")
        for sid, n in stories:
            if sid in story_home:
                errs.append(f"{cpath}:{n}: story '{sid}' already in {story_home[sid]}")
            story_home[sid] = d.name
        langs = ["te", "hi"] + (["kn"] if (ROOT / "content" / "kn" / "banned_feedback.txt").exists()
                                and any(e["f"].get("kn") or e["f"].get("a-kn") for e in entries) else [])
        for lg in langs:
            texts = {f"{d.name}:{e['kind']}:{e['id']}": e["f"].get(lg, "")
                     for e in entries if e["kind"] in ("SAY", "ASK", "KIND")}
            texts.update({f"{d.name}:CHILD-ASKS:{e['id']}": e["f"].get(f"a-{lg}", "")
                          for e in entries if e["kind"] == "CHILD-ASKS"})
            errs += banned_hits(lg, texts)
        for iid, info in images.items():
            g = all_images.setdefault(iid, {"kind": info.get("kind"), "graphic": False, "real": False,
                                            "shows": info.get("shows", ""), "used": []})
            if g["kind"] != info.get("kind"):
                warns.append(f"image '{iid}' is '{g['kind']}' in one folder and '{info.get('kind')}' in {d.name}")
            g["graphic"] |= info.get("graphic") == "yes"
            g["real"] |= info.get("real") == "yes"
            g["used"].append(d.name)
        index.append((d.name, header, len(stories), len(entries), len(images)))

    out = ["CHIKUU CURRICULUM INDEX (generated by studio/curriculum_check.py; do not edit)", "",
           f"{len(index)} curricula, {sum(i[2] for i in index)} stories, {n_entries} entries, "
           f"{len(all_images)} different pictures.", "",
           f"{'folder':32} {'ages':5} {'area':10} {'day':4} {'tradition':9} months / title"]
    for name, h, ns, ne, ni in sorted(index, key=lambda i: (i[1].get("AREA", ""), i[1].get("AGES", ""), i[0])):
        out.append(f"{name:32} {h.get('AGES', ''):5} {h.get('AREA', ''):10} {h.get('DAY', ''):4} "
                   f"{h.get('TRADITION', ''):9} {h.get('MONTHS', '')} / {h.get('TITLE-EN', '')}"
                   + (f"  [{ns} stories]" if ns else ""))
    (CUR / "INDEX.txt").write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")

    n_g = sum(1 for v in all_images.values() if v["graphic"])
    n_r = sum(1 for v in all_images.values() if v["real"])
    img = ["CHIKUU: EVERY PICTURE NEEDED (generated by studio/curriculum_check.py; do not edit)", "",
           f"{len(all_images)} pictures: {n_g} drawn (graphic), {n_r} real photos.",
           "Sizes: card/letter 1024x1024, scene/page 1920x1080. Files: images/graphic/<id>.webp, images/real/<id>.webp",
           "", f"{'id':34} {'kind':7} {'graphic':8} {'real':5} shows  (used in)"]
    for iid in sorted(all_images, key=lambda k: (all_images[k]["kind"] or "", k)):
        v = all_images[iid]
        img.append(f"{iid:34} {v['kind'] or '':7} {'yes' if v['graphic'] else 'no':8} "
                   f"{'yes' if v['real'] else 'no':5} {v['shows']}  ({', '.join(v['used'])})")
    (CUR / "IMAGES-ALL.txt").write_text("\n".join(img) + "\n", encoding="utf-8", newline="\n")

    if not quiet:
        for w in warns:
            print("warn:", w)
    for e in errs:
        print("FAIL:", e)
    print(f"{len(index)} curricula, {n_entries} entries, {len(story_home)} stories, {len(all_images)} pictures; "
          f"{len(errs)} problems, {len(warns)} warnings")
    return 1 if errs else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
