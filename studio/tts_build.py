"""Render every voice line to audio and write its viseme track (LLD 15.3, 15.4).

For each line in content/<lang>/lines.json ({word} lines once per word, id + "." + wordId):
  1. content/audio/<lang>/<lineId>.wav  via the backend's POST /dev/tts (Sarvam bulbul), skipped when the text
     is unchanged (hash cache in content/audio/<lang>/tts_cache.json) and the file is there.
  2. content/audio/<lang>/<lineId>.vis  {"durMs", "v": [[ms, shape]…], "env": [20 ms loudness 0..1], "src"}
     src "audio": shapes stretched over the voiced part of the real audio, env measured from it.
     src "text":  no audio yet; duration estimated from the text, env estimated from the shapes.
  3. content/audio/<lang>/index.json  one row per rendered line: id, role, text, durMs, audio (true/false).

The backend must be running (chikuu/server/start.cmd) with SARVAM_API_KEY set; the bearer token is read from
chikuu/server/.env (CHIKUU_DEV_TOKEN) and never printed. Without them the script still writes every .vis from
text and says clearly that audio is missing.

Run:  python studio/tts_build.py [--lang te hi kn] [--backend http://127.0.0.1:8787] [--force] [--text-only]
Voices: content/characters.json friends[].voice (speakers per language, pitch, pace, loudness). A line is spoken by the
friend in its role; a topic line by the topic's HOST (voice_for). A language a friend has no speaker for uses the
backend default. The friend's pitch, pace and loudness are sent too, and are part of the cache key.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import time
import urllib.error
import urllib.request
import wave
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import visemes  # noqa: E402
from keys_and_collisions import kannada_to_telugu  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
CONTENT = ROOT / "content"
ENV_FILE = ROOT / "server" / ".env"
LANG_CODES = {"te": "te-IN", "hi": "hi-IN", "kn": "kn-IN", "en": "en-IN"}
SAMPLE_RATE = 24000
STEP_MS = 20
CACHE_TAG = "bulbul-v1"  # change to force a re-render of everything


def load_voices() -> dict[str, dict]:
    """Friend id -> voice block from content/characters.json."""
    reg = json.loads((CONTENT / "characters.json").read_text(encoding="utf-8"))
    return {f["id"]: f.get("voice") or {} for f in reg["friends"]}


def voice_for(voices: dict[str, dict], friend: str | None, lang: str) -> str | None:
    """The Sarvam speaker for a friend (a line's role, or a topic's HOST) in one language; None = backend default."""
    return (voices.get(friend or "") or {}).get("speakers", {}).get(lang)


def prosody_for(voices: dict[str, dict], friend: str | None) -> dict:
    """The friend's pitch / pace / loudness for POST /dev/tts (only the ones set)."""
    v = voices.get(friend or "") or {}
    return {k: v[k] for k in ("pitch", "pace", "loudness") if k in v}


def read_token() -> str | None:
    if not ENV_FILE.exists():
        return None
    for line in ENV_FILE.read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("CHIKUU_DEV_TOKEN="):
            return line.split("=", 1)[1].strip().strip('"') or None
    return None


def expand_lines(lang: str) -> list[dict]:
    words = json.loads((CONTENT / "words.json").read_text(encoding="utf-8"))
    lines = json.loads((CONTENT / lang / "lines.json").read_text(encoding="utf-8"))["lines"]
    out = []
    for ln in lines:
        if "{word}" in ln["text"]:
            for w in words:
                out.append({"id": f"{ln['id']}.{w['id']}", "role": ln["role"], "word": w["id"],
                            "text": ln["text"].replace("{word}", w[lang]["script"]), "tags": ln.get("tags", [])})
        else:
            out.append({"id": ln["id"], "role": ln["role"], "text": ln["text"], "tags": ln.get("tags", [])})
    return out


def backend_status(url: str) -> tuple[bool, str]:
    try:
        with urllib.request.urlopen(url + "/health", timeout=3) as r:
            h = json.loads(r.read().decode("utf-8"))
    except Exception as e:  # noqa: BLE001 - any failure means "no backend"
        return False, f"backend not reachable at {url} ({type(e).__name__}); start chikuu/server/start.cmd"
    if not h.get("sarvam"):
        return False, "backend is up but SARVAM_API_KEY is not set in chikuu/server/.env"
    if h.get("devRoutes") is False:
        return False, "backend dev routes are off (CHIKUU_DEV_ROUTES=0)"
    return True, "backend ok"


def tts(url: str, token: str, text: str, lang: str, speaker: str | None, prosody: dict | None = None) -> bytes:
    body = {"text": text, "lang": LANG_CODES[lang], "sampleRate": SAMPLE_RATE, **(prosody or {})}
    if speaker:
        body["speaker"] = speaker
    data = json.dumps(body, ensure_ascii=False).encode("utf-8")
    for attempt in range(4):
        req = urllib.request.Request(url + "/dev/tts", data=data, method="POST", headers={
            "content-type": "application/json", "authorization": f"Bearer {token}"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504) and attempt < 3:
                time.sleep(2 ** attempt)
                continue
            detail = e.read()[:300].decode("utf-8", "replace")
            raise RuntimeError(f"HTTP {e.code}: {detail}") from None
    raise RuntimeError("gave up after retries")


def read_wav(path: Path) -> tuple[np.ndarray, int]:
    try:
        with wave.open(str(path), "rb") as w:
            sr, n, width, ch = w.getframerate(), w.getnframes(), w.getsampwidth(), w.getnchannels()
            raw = w.readframes(n)
        dtype = {1: np.uint8, 2: np.int16, 4: np.int32}[width]
        x = np.frombuffer(raw, dtype=dtype).astype(np.float32)
        if width == 1:
            x -= 128
        x = x.reshape(-1, ch).mean(axis=1)
    except (wave.Error, KeyError):
        from scipy.io import wavfile
        sr, x = wavfile.read(str(path))
        x = np.asarray(x, dtype=np.float32)
        if x.ndim > 1:
            x = x.mean(axis=1)
    return x, sr


def vis_from_audio(text: str, path: Path) -> dict:
    x, sr = read_wav(path)
    text = kannada_to_telugu(text)  # visemes.py knows Telugu, and Kannada letters map 1:1 onto it
    dur_ms = int(round(len(x) * 1000 / sr))
    hop = max(1, sr * STEP_MS // 1000)
    frames = [x[i:i + hop] for i in range(0, len(x), hop)]
    rms = np.array([float(np.sqrt(np.mean(f * f))) if len(f) else 0.0 for f in frames])
    ref = float(np.percentile(rms, 95)) if len(rms) else 0.0
    env = np.clip(rms / ref, 0, 1) if ref > 0 else np.zeros_like(rms)
    voiced = np.nonzero(env > 0.1)[0]
    start = int(voiced[0]) * STEP_MS if len(voiced) else 0
    end = min(dur_ms, (int(voiced[-1]) + 1) * STEP_MS) if len(voiced) else dur_ms
    return {"durMs": dur_ms, "v": visemes.track(text, dur_ms, start, end),
            "env": [round(float(e), 2) for e in env], "src": "audio"}


def vis_from_text(text: str) -> dict:
    text = kannada_to_telugu(text)
    dur = visemes.estimate_ms(text)
    pairs = visemes.track(text, dur)
    return {"durMs": dur, "v": pairs, "env": visemes.env_from_track(pairs, dur, STEP_MS), "src": "text"}


def line_hash(line: dict, lang: str, speaker: str | None, prosody: dict | None = None) -> str:
    key = [CACHE_TAG, LANG_CODES[lang], SAMPLE_RATE, speaker, line["text"]]
    if prosody:  # left out when empty, so lines without settings keep their old hash
        key.append(sorted(prosody.items()))
    key = json.dumps(key, ensure_ascii=False)
    return hashlib.sha256(key.encode("utf-8")).hexdigest()


def build_lang(lang: str, args, audio_ok: bool, token: str | None) -> dict:
    out_dir = CONTENT / "audio" / lang
    out_dir.mkdir(parents=True, exist_ok=True)
    cache_path = out_dir / "tts_cache.json"
    cache = json.loads(cache_path.read_text(encoding="utf-8")) if cache_path.exists() else {}
    voices = load_voices()
    lines = expand_lines(lang)
    stats = {"lines": len(lines), "rendered": 0, "cached": 0, "missing": 0, "stale": 0, "failed": []}
    index = []
    for ln in lines:
        wav = out_dir / f"{ln['id']}.wav"
        speaker = voice_for(voices, ln["role"], lang)
        prosody = prosody_for(voices, ln["role"])
        h = line_hash(ln, lang, speaker, prosody)
        fresh = wav.exists() and cache.get(ln["id"]) == h and not args.force
        if not fresh and audio_ok:
            try:
                wav.write_bytes(tts(args.backend, token, ln["text"], lang, speaker, prosody))
                cache[ln["id"]] = h
                stats["rendered"] += 1
                fresh = True
            except Exception as e:  # noqa: BLE001 - reported, the build carries on
                stats["failed"].append(f"{ln['id']}: {e}")
        elif fresh:
            stats["cached"] += 1
        if fresh:
            vis = vis_from_audio(ln["text"], wav)
        else:
            vis = vis_from_text(ln["text"])
            stats["stale" if wav.exists() else "missing"] += 1
        (out_dir / f"{ln['id']}.vis").write_text(json.dumps(vis, separators=(",", ":")) + "\n", encoding="utf-8")
        index.append({"id": ln["id"], "role": ln["role"], "text": ln["text"], "durMs": vis["durMs"],
                      "audio": bool(fresh), "vis": f"{ln['id']}.vis", **({"word": ln["word"]} if "word" in ln else {})})
        cache_path.write_text(json.dumps(cache, indent=0, sort_keys=True) + "\n", encoding="utf-8")
    (out_dir / "index.json").write_text(json.dumps(index, ensure_ascii=False, indent=0) + "\n", encoding="utf-8")
    expected = {f"{ln['id']}.{ext}" for ln in lines for ext in ("wav", "vis")}
    stats["orphans"] = sorted(p.name for p in out_dir.iterdir()
                              if p.suffix in (".wav", ".vis") and p.name not in expected)
    return stats


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description="Render Chikuu voice lines and viseme tracks")
    ap.add_argument("--lang", nargs="+", default=["te", "hi", "kn"])
    ap.add_argument("--backend", default="http://127.0.0.1:8787")
    ap.add_argument("--force", action="store_true", help="re-render all audio")
    ap.add_argument("--text-only", action="store_true", help="do not call the backend; .vis from text")
    args = ap.parse_args(argv)

    token = read_token()
    if args.text_only:
        audio_ok, why = False, "--text-only"
    elif not token:
        audio_ok, why = False, f"no CHIKUU_DEV_TOKEN in {ENV_FILE} (run chikuu/server/setup.cmd)"
    else:
        audio_ok, why = backend_status(args.backend)
    print(f"Audio: {'ON' if audio_ok else 'OFF'} ({why})")

    bad = False
    for lang in args.lang:
        s = build_lang(lang, args, audio_ok, token)
        print(f"[{lang}] {s['lines']} lines: {s['rendered']} rendered, {s['cached']} unchanged, "
              f"{s['missing']} without audio, {s['stale']} with OLD audio (text changed)")
        for f in s["failed"]:
            print(f"  FAILED {f}")
            bad = True
        if s["orphans"]:
            print(f"  {len(s['orphans'])} old file(s) no longer used, e.g. {s['orphans'][0]}")
        if s["missing"] or s["stale"]:
            print(f"  AUDIO MISSING for {s['missing'] + s['stale']} line(s): their .vis files use "
                  f"estimated timing. Re-run when the backend has a Sarvam key.")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
