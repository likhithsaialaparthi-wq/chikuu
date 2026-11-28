"""Viseme tracks (LLD 15.4): the syllable → mouth-shape rule ported from puppet/puppet.js `schedule()`.

Port notes (keep in step with puppet.js and the Dart `viseme.dart`):
- Same shapes, durations and rules. The random amplitude of the JS version is not part of a .vis file
  (the loudness envelope `env` carries the opening), so it is left out and the output is deterministic.
- Graphemes: a base letter plus its combining marks; a virama ends the cluster (legacy segmentation),
  so క్క is "క్" (rest, 95 ms) + "క" (A, 170 ms), as in browsers without Unicode 15.1 conjunct clusters.
"""
from __future__ import annotations

import re
import unicodedata

SHAPES = ("rest", "A", "I", "U", "E", "O", "closed", "smile")
OPENING = {"rest": 0.0, "A": 0.9, "I": 0.35, "U": 0.35, "E": 0.5, "O": 0.7, "closed": 0.0, "smile": 0.1}

_INDIC = re.compile(r"[ऀ-ॿఀ-౿]")
_VOWELS = [
    (re.compile(r"[ాఆఅाआअ]"), "A"),
    (re.compile(r"[ిీఇఈिीइई]"), "I"),
    (re.compile(r"[ుూఉఊुूउऊ]"), "U"),
    (re.compile(r"[ెేైఎఏఐेैएऐ]"), "E"),
    (re.compile(r"[ొోౌఒఓఔोौओऔ]"), "O"),
]
_VIRAMA = ("్", "्")
_LIPS = re.compile(r"^[పఫబభమपफबभम]")
_PUNCT = re.compile(r"[!?.,।…:;\"“”]")


def graphemes(text: str) -> list[str]:
    out: list[str] = []
    for ch in unicodedata.normalize("NFC", text):
        if out and unicodedata.category(ch) in ("Mn", "Mc") and not out[-1].endswith(_VIRAMA):
            out[-1] += ch
        else:
            out.append(ch)
    return out


def viseme_of(g: str) -> str:
    for ch in reversed(g):
        if ch in _VIRAMA:
            return "rest"
        for rx, v in _VOWELS:
            if rx.match(ch):
                return v
    return "A"


def schedule(text: str) -> list[tuple[str, float]]:
    """[(shape, ms)] for a text, exactly as puppet.js schedule() (without amp)."""
    out: list[tuple[str, float]] = []
    for g in graphemes(text):
        if g.isspace():
            out.append(("rest", 90))
            continue
        if _PUNCT.search(g):
            out.append(("rest", 260))
            continue
        if _INDIC.search(g):
            v = viseme_of(g)
            d = 95 if v == "rest" else 170
            if _LIPS.match(g):
                out.append(("closed", d * 0.35))
                out.append((v, d * 0.65))
            else:
                out.append((v, d))
            if "ం" in g or "ं" in g:
                out.append(("U", 50))
            continue
        m = {"a": "A", "e": "E", "i": "I", "o": "O", "u": "U"}.get(g.lower())
        if m:
            out.append((m, 110))
        else:
            out.append(("closed" if g.lower() in ("p", "b", "m") else "rest", 60))
    return out


def estimate_ms(text: str) -> int:
    return int(round(sum(d for _, d in schedule(text))))


def track(text: str, dur_ms: int, start_ms: int = 0, end_ms: int | None = None) -> list[list]:
    """(ms, shape) pairs: the schedule stretched to fill [start_ms, end_ms] of a dur_ms clip."""
    end_ms = dur_ms if end_ms is None else end_ms
    segs = schedule(text)
    total = sum(d for _, d in segs) or 1.0
    scale = max(end_ms - start_ms, 1) / total
    pairs: list[list] = []
    if start_ms > 0:
        pairs.append([0, "rest"])
    t = float(start_ms)
    for shape, d in segs:
        ms = int(round(t))
        if not pairs or pairs[-1][1] != shape:
            if pairs and pairs[-1][0] == ms:
                pairs[-1][1] = shape
            else:
                pairs.append([ms, shape])
        t += d * scale
    if pairs[-1][1] != "rest":
        pairs.append([int(round(t)), "rest"])
    return pairs


def env_from_track(pairs: list[list], dur_ms: int, step: int = 20) -> list[float]:
    """Estimated loudness every `step` ms from the shapes' openings (used when there is no audio)."""
    env = []
    k = 0
    for t in range(0, dur_ms, step):
        while k + 1 < len(pairs) and pairs[k + 1][0] <= t:
            k += 1
        env.append(round(OPENING[pairs[k][1]], 2))
    return env
