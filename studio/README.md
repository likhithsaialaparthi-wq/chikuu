# Chikuu content studio

Python 3.13 with numpy (and scipy as a WAV fallback). Everything runs from `build.cmd`, so the PowerShell script block does not matter.

**One step:** double-click `studio\build.cmd` (or run it in a terminal). For real voices, first start `server\start.cmd` with `SARVAM_API_KEY` set in `server\.env`.

| Script | What it does |
|---|---|
| `keys_and_collisions.py` | Transliteration (LLD 7.3) and phonetic keys (7.4); fills `keys` in `content/words.json` (per language and the union) and `categories.json`. Fails on word collisions (7.6), on any line or app string containing a banned feedback word by key prefix (§9), and on blocklist/connective words equal to a word's key. `--check` writes nothing; `--strict` applies the literal 7.6 limit (see below). |
| `test_keys_and_collisions.py` | Unit tests: 7.3/7.4 rules and every 7.5 vector, against the real `words.json`. `python -m unittest discover -s studio` |
| `visemes.py` | `schedule()` ported from `puppet/puppet.js` (syllable → mouth shape). |
| `tts_build.py` | Renders every line (`{word}` lines once per word) to `content/audio/<lang>/<lineId>.wav` through `POST /dev/tts`, skipping unchanged text (hash cache `tts_cache.json`). Writes `<lineId>.vis` (LLD 15.4) and `index.json`. Without the backend or key it writes `.vis` from text with estimated timing (`"src":"text"`) and says audio is missing. |
| `build_pack.py` | `content/<lang>/manifest.json` with sha256 and size of every file (LLD 15.1); version goes up when anything changes. |
| `review_checklist.py` | `content/REVIEW-CHECKLIST.md`, every Telugu, Hindi and Kannada string for a native speaker. |

## Decisions to know
- **Collision rule (7.6).** Keys are compared per session language (te, hi, kn, en separately). The build **fails** when one word's key is within `allowed` of another's (a wrong word could be accepted). Pairs exactly at `allowed + 1` (the literal 7.6 limit) only give a kind retry, never an accept, so they are listed as warnings; with English aliases about 70 such pairs are unavoidable (e.g. mango / monkey). `--strict` turns them into failures.
- Aliases such as "mamidi pandu" are not stored: "… pandu" compounds collide with each other, and the single word ("mamidi") already matches a heard "mamidi pandu" (7.5 vector).
- `.wav` files are git-ignored by the repo's `.gitignore`; the `.vis`, `index.json` and manifests are committed. Re-run `build.cmd` after audio is generated so the manifests list the audio.
- Each line uses the voice of the friend who speaks it (its role, or the topic HOST): `voice.speakers[lang]` in `content/characters.json`. A language with no speaker uses the backend default. The friend's pitch, pace and loudness are sent with it; changing them re-renders that friend's lines.
