"""Picks the nearest stand-in for every library picture that is not drawn or photographed yet.

  python studio/stand_ins.py [library_dir] [out_json]

Defaults: library/ and apps/phone/assets/library/stand_ins.json.
For each image id used in the packs with no file in images/graphic or images/real, in this order:
  letter  - te/hi/kn/en letter cards: the letter itself (taken from the art brief)
  number  - number-N: the digit(s)
  clock   - clock-H-MM: a clock face at that time
  colour  - colour-<name>: a colour swatch
  coins / notes - coin-5, coins-5-2-1, note-10: each coin or note with its value
  photo   - the closest real photo we already have, by the words in the id (e.g. bee-flower-garden -> bee-flower)
  emoji   - a matching emoji (with a count when the brief asks for N things, e.g. "eight small clay diyas")
Ids with no match get nothing; the app then shows its plain placeholder.
The app reads the JSON (apps/phone/lib/library/stand_ins.dart). Re-run after the library or photos change.
"""
import json
import pathlib
import re
import sys
import unicodedata

ROOT = pathlib.Path(__file__).resolve().parents[1]
LIB = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "library"
OUT = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "apps/phone/assets/library/stand_ins.json"

COLOURS = {"red", "yellow", "green", "blue", "orange", "white", "black", "brown", "grey", "gray", "pink", "purple"}
NUM_WORDS = {w: i for i, w in enumerate(
    "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen "
    "sixteen seventeen eighteen nineteen twenty".split())}
STOP = set("""fest scene numbers number letter to the and of a an en te hi kn my day story rhyme planning sequencing
memory position opposite measure prov habit habits manners safety feelings feeling b c in on under with odd one is it
this that at for from by up down little big small long short tall more less than first next last then good bad new old
compare action pose time very many some all who what which where how page""".split())

# Words the Unicode names don't cover, or where a better picture exists for an Indian child.
OVERRIDE = {
    "amma": "👩", "mother": "👩", "mom": "👩", "nanna": "👨", "father": "👨", "dad": "👨",
    "thatha": "👴", "grandfather": "👴", "tata": "👴", "ammamma": "👵", "nanamma": "👵", "grandmother": "👵",
    "paati": "👵", "ajji": "👵", "dadi": "👵", "nani": "👵", "baby": "👶", "boy": "👦", "girl": "👧",
    "child": "🧒", "children": "🧒", "kid": "🧒", "kids": "🧒", "friend": "🧒", "friends": "🧒", "family": "👪",
    "teacher": "🧑‍🏫", "doctor": "🧑‍⚕️", "nurse": "🧑‍⚕️", "police": "👮", "farmer": "🧑‍🌾", "cook": "🧑‍🍳",
    "king": "🤴", "raja": "🤴", "akbar": "🤴", "queen": "👸", "rani": "👸", "birbal": "🧔", "tenali": "🧔",
    "raman": "🧔", "betal": "👻", "vetal": "👻", "vikram": "🤴", "krishna": "🪈", "ganesha": "🐘", "ganesh": "🐘",
    "hanuman": "🐒", "diya": "🪔", "diyas": "🪔", "deepam": "🪔", "lamp": "🪔", "rangoli": "🎨", "muggu": "🎨",
    "kolam": "🎨", "kite": "🪁", "laddu": "🍬", "sweet": "🍬", "sweets": "🍬", "idli": "🍚", "rice": "🍚",
    "pongal": "🍚", "dosa": "🫓", "roti": "🫓", "chapati": "🫓", "temple": "🛕", "mosque": "🕌", "church": "⛪",
    "school": "🏫", "home": "🏠", "house": "🏠", "crow": "🐦‍⬛", "sparrow": "🐦", "bird": "🐦", "hare": "🐇",
    "rabbit": "🐇", "tortoise": "🐢", "banyan": "🌳", "tree": "🌳", "rain": "🌧️", "sun": "☀️", "sunny": "☀️",
    "star": "⭐", "moon": "🌙", "night": "🌙", "water": "💧", "milk": "🥛", "book": "📖", "ball": "⚽",
    "umbrella": "☂️", "train": "🚆", "hand": "✋", "hands": "✋", "eye": "👁️", "tv": "📺", "television": "📺",
    "winter": "❄️", "tap": "🚰", "love": "❤️", "heart": "❤️", "card": "💌", "calendar": "📅", "swing": "🛝",
    "ship": "🚢", "medicine": "💊", "plate": "🍽️", "helmet": "⛑️", "sleep": "😴", "sleeping": "😴", "run": "🏃",
    "running": "🏃", "clap": "👏", "dance": "💃", "dancing": "💃", "brush": "🪥", "happy": "😊", "sad": "😢",
    "angry": "😠", "scared": "😨", "afraid": "😨", "hug": "🤗", "birthday": "🎂", "drawing": "🖍️", "draw": "🖍️",
    "seed": "🌱", "sprout": "🌱", "plant": "🪴", "box": "📦", "basket": "🧺", "rope": "🪢", "pencil": "✏️",
    "stick": "🪵", "sticks": "🪵", "india": "🇮🇳", "diwali": "🪔", "deepavali": "🪔", "holi": "🎨",
    "sankranti": "🪁", "christmas": "🎄", "eid": "🌙", "ramzan": "🌙", "ugadi": "🥭", "bathukamma": "🌸",
    "dussehra": "🏹", "dasara": "🏹", "onam": "🌼", "flower": "🌸", "flowers": "🌸", "marigold": "🌼",
    "egg": "🥚", "eggs": "🥚", "bangle": "⭕", "chappal": "🩴", "marble": "🔵", "fish": "🐟", "cow": "🐄",
    "dog": "🐕", "cat": "🐈", "pig": "🐖", "horse": "🐎", "goat": "🐐", "sheep": "🐑", "mouse": "🐁",
    "snake": "🐍", "frog": "🐸", "owl": "🦉", "fox": "🦊", "bear": "🐻", "deer": "🦌", "crocodile": "🐊",
    "jackal": "🦊", "wolf": "🐺", "parrot": "🦜", "peacock": "🦚", "dove": "🕊️", "doves": "🕊️", "duck": "🦆",
    "hen": "🐔", "chicken": "🐔", "clock": "🕒", "phone": "📱", "car": "🚗", "bus": "🚌", "cycle": "🚲",
    "bicycle": "🚲", "road": "🛣️", "fire": "🔥", "gold": "🪙", "golden": "🪙", "coin": "🪙", "money": "🪙",
    "bell": "🔔", "music": "🎵", "song": "🎵", "drum": "🥁", "flute": "🪈", "salt": "🧂", "soap": "🧼",
    "comb": "🪮", "window": "🪟", "door": "🚪", "bed": "🛏️", "chair": "🪑", "key": "🔑", "gift": "🎁",
    "cake": "🎂", "food": "🍛", "lunch": "🍛", "dinner": "🍛", "breakfast": "🍛", "eat": "🍛", "eating": "🍛",
    "teeth": "🦷", "tooth": "🦷", "wash": "🧼", "bath": "🛁", "rainbow": "🌈", "cloud": "☁️", "wind": "🌬️",
    "mountain": "⛰️", "river": "🏞️", "sea": "🌊", "pond": "🪷", "lotus": "🪷", "well": "🪣", "pot": "🏺",
    "building": "🏢", "gurdwara": "🙏", "berry": "🫐", "berries": "🫐", "wheat": "🌾", "harvest": "🌾",
    "field": "🌾", "kitchen": "🍳", "earth": "🌍", "world": "🌍", "sour": "🍋", "lemon": "🍋", "drink": "🥤",
    "juice": "🧃", "throw": "🥎", "catch": "🥎", "jump": "🤸", "namaste": "🙏", "pray": "🙏", "prayer": "🙏",
    "thank": "🙏", "sorry": "🙏", "share": "🤝", "sharing": "🤝", "help": "🤝", "helping": "🤝", "turn": "🔁",
    "turns": "🔁", "wait": "⏳", "queue": "🧍", "notebook": "📓", "bag": "🎒", "pen": "🖊️", "eraser": "🧽",
    "tray": "🍽️", "buttermilk": "🥛", "bun": "🍞", "buns": "🍞", "bread": "🍞", "buddha": "🧘", "statue": "🗿",
    "sock": "🧦", "socks": "🧦", "cap": "🧢", "spicy": "🌶️", "taste": "👅", "boat": "🚣", "vallam": "🚣",
    "strong": "💪", "arm": "💪", "fearless": "💪", "brave": "💪", "upma": "🍲", "kettle": "🫖",
    "lion": "🦁", "tiger": "🐯", "elephant": "🐘", "monkey": "🐒", "camel": "🐫", "zebra": "🦓",
}


def emoji_index():
    """Unicode emoji names -> emoji: whole name, and single-word names."""
    full, word = {}, {}
    ranges = [(0x1F300, 0x1F5FF), (0x1F600, 0x1F64F), (0x1F680, 0x1F6FF), (0x1F900, 0x1F9FF), (0x1FA70, 0x1FAFF)]
    for a, b in ranges:
        for cp in range(a, b + 1):
            try:
                name = unicodedata.name(chr(cp)).lower()
            except ValueError:
                continue
            if any(x in name for x in ("emoji modifier", "regional", "squared", "circled", "negative", "tag ", "button")):
                continue
            # U+1F300-1F5FF has text-style symbols: ask for the colour picture (U+FE0F)
            full.setdefault(name, chr(cp) + ("️" if cp <= 0x1F5FF else ""))
            parts = name.split()
            if len(parts) == 1:
                word.setdefault(name, chr(cp))
    for name, ch in list(full.items()):           # e.g. "hot pepper" -> pepper, "water buffalo" -> buffalo
        parts = name.split()
        last = parts[-1]
        if (len(parts) == 2 and last not in word and last not in STOP and len(last) > 2
                and not re.search(r"(ing|ed)$", last) and not 0x1F500 <= ord(ch[0]) <= 0x1F5FF):
            word[last] = ch
    return full, word


FULL, WORD = emoji_index()


def singular(w):
    if w.endswith("ies") and len(w) > 4:
        return w[:-3] + "y"
    if re.search(r"(oes|ches|shes|xes|sses)$", w):
        return w[:-2]
    if w.endswith("s") and not w.endswith("ss") and len(w) > 3:
        return w[:-1]
    return w


def emoji_for(words):
    for i, w in enumerate(words):
        if i + 1 < len(words) and f"{w} {words[i + 1]}" in FULL:
            return FULL[f"{w} {words[i + 1]}"]
        for c in (w, singular(w)):
            if c in OVERRIDE:
                return OVERRIDE[c]
            if c in STOP or len(c) < 3:
                continue
            if c in WORD:
                return WORD[c]
    return None


SERIES = {"birbal", "tenali", "raman", "betal", "vetal", "akbar", "panchatantra", "jataka"}


def tokens(image_id):
    """Id words; story-series names (birbal-, betal-...) go last so the scene's own words win."""
    t = [w for w in re.split(r"[-_]", image_id.lower()) if w and not re.fullmatch(r"p?\d+|[a-z]", w)]
    return [w for w in t if w not in SERIES] + [w for w in t if w in SERIES]


def stand_in(image_id, shows, photos):
    m = re.fullmatch(r"(te|hi|kn)-letter-.+", image_id)
    if m:
        glyph = re.search(r"letter\s+(\S+)", shows)
        if glyph and not glyph.group(1).isascii():
            return {"letter": glyph.group(1).strip(",.")}
        return None
    m = re.fullmatch(r"letter-([a-z])", image_id)
    if m:
        return {"letter": m.group(1).upper()}
    m = re.fullmatch(r"number-(\d+)", image_id)
    if m:
        return {"number": int(m.group(1))}
    m = re.fullmatch(r"clock-(\d{1,2})-(\d{2})", image_id)
    if m:
        return {"clock": f"{int(m.group(1))}:{m.group(2)}"}
    # money: coins/notes drawn with their value, so "which is the 5 rupee coin?" can be answered
    m = re.fullmatch(r"coin-(\d+)", image_id) or re.fullmatch(r"coins((?:-\d+)+)", image_id)
    if m:
        return {"coins": [int(v) for v in m.group(1).strip("-").split("-")]}
    m = re.fullmatch(r"coins-count-(\d+)", image_id)
    if m:
        return {"coins": [1] * min(int(m.group(1)), 20)}
    m = re.fullmatch(r"note-(\d+)", image_id)
    if m:
        return {"notes": [int(m.group(1))]}
    m = re.fullmatch(r"colour-([a-z]+)", image_id)
    if m and m.group(1) in COLOURS:
        return {"colour": "grey" if m.group(1) == "gray" else m.group(1)}

    toks = tokens(image_id)
    # "eight small clay diyas" / "16 balloons": the thing, that many times (counting pictures need the count)
    count = None
    cm = re.match(r"\s*(\d{1,2}|" + "|".join(NUM_WORDS) + r")\s+(.*)", shows.lower())
    if cm:
        n = int(cm.group(1)) if cm.group(1).isdigit() else NUM_WORDS[cm.group(1)]
        if 2 <= n <= 20:
            count = n
            thing = emoji_for(re.findall(r"[a-z]+", cm.group(2))[:6])
            if thing:
                return {"emoji": thing, "count": count}

    # nearest real photo: the longest run of id words that names a photo we have
    for n in (3, 2, 1):
        for i in range(len(toks) - n + 1):
            run = toks[i:i + n]
            if n == 1 and run[0] in STOP:
                continue
            for cand in ("-".join(run), "-".join(singular(t) for t in run)):
                if cand in photos:
                    return {"photo": cand, "count": count} if count else {"photo": cand}

    words = re.findall(r"[a-z]+", shows.lower())
    e = emoji_for(toks) or emoji_for(words[:14])
    return {"emoji": e} if e else None


def main():
    have = {f.stem for d in ("graphic", "real") for f in (LIB / "images" / d).glob("*.webp")}
    photos = {f.stem for f in (LIB / "images/real").glob("*.webp")}
    briefs, used = {}, set()
    for pack in sorted((LIB / "packs").glob("*.json")):
        d = json.loads(pack.read_text(encoding="utf-8"))
        for i, v in (d.get("images") or {}).items():
            briefs.setdefault(i, (v or {}).get("shows", ""))
        for b in d.get("blocks", []):
            for e in b.get("entries", []):
                if e.get("image"):
                    used.add(e["image"])
    out, kinds = {}, {}
    for i in sorted(used - have):
        s = stand_in(i, briefs.get(i, ""), photos)
        if s:
            out[i] = s
            k = next(iter(s))
            kinds[k] = kinds.get(k, 0) + 1
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":"), sort_keys=True), encoding="utf-8")
    missing = len(used - have)
    print(f"{len(used)} pictures used, {len(have & used)} have a file, {missing} missing; "
          f"stand-ins for {len(out)}: {kinds}; none for {missing - len(out)}")


if __name__ == "__main__":
    main()
