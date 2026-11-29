# Chikuu backend (local)

A small Node server that the phone app talks to. It holds the API keys and talks to **Sarvam** (speech) and **Claude** (the parent-plan helper). It follows `08-LOW-LEVEL-DESIGN.md` §6, §12 and §13. The task list is in `BACKEND-TASKS.md`.

Needs Node 22 or newer (already on this laptop). Everything runs from `.cmd` files, so PowerShell's script block doesn't matter.

## First time
1. Double-click **`setup.cmd`** (or run it in a terminal). It installs packages, creates `.env` with a private token, and opens it in Notepad.
2. Paste your keys into `.env`, then save and close Notepad:
   - `SARVAM_API_KEY=`: from https://indus.sarvam.ai/key-management
   - `ANTHROPIC_API_KEY=` (optional, only for the plan helper)

## Every time
- **`start.cmd`**: starts the backend. Leave this window open. It prints the address the phone will use (for example `http://192.168.1.35:8787`).
- **`check.cmd`**: in a second window, checks everything end to end with your real keys: text → speech, speech → text, a live stream through the relay, and the Claude plan.

## Try things yourself (second window, while start.cmd runs)
| Command | What it does |
|---|---|
| `say.cmd` | Sarvam says "ఏనుగు. ఏనుగు. ఇప్పుడు నువ్వు చెప్పు!", saves `say-te-IN.wav` and plays it |
| `say.cmd --lang hi-IN` | The same in Hindi |
| `hear.cmd say-te-IN.wav` | What Sarvam hears in a recording (wav, mp3, m4a…), in script and in roman letters |
| `hear.cmd me.m4a --mode translit` | Your own recording (Windows Sound Recorder), with roman output |
| `stream.cmd say-te-IN.wav` | Streams a 16 kHz WAV through the live relay exactly as the phone will (hold-to-talk) and prints every event with its time, including the time from "button released" to the final text |
| `stream.cmd say-te-IN.wav --vad` | The same in hands-free mode |
| `plan.cmd "aaj sirf fruits, 10 minute"` | Which categories Claude thinks the parent meant |
| `test.cmd` | The automated tests (fake Sarvam and fake Claude, no keys or internet needed) |

Results are also saved as `hear-result.json` / `stream-result.json`. The console may show Telugu letters as boxes; the files are correct.

## For the phone app (later)
All calls send `Authorization: Bearer <CHIKUU_DEV_TOKEN from .env>`.

| Call | Use |
|---|---|
| `GET /health` | Is the backend up, and which keys are set (no token needed) |
| `WS /stt-proxy?lang=te-IN&mode=codemix&endpointing=manual&keyterms=["enugu","ఏనుగు"]` | **One socket per child turn.** Send raw PCM (16-bit, 16 kHz, mono, ~100 ms per binary frame), plus `{"type":"start"}` on button-down and `{"type":"finish"}` on release (`{"type":"cancel"}` to drop). You get back `ready`, `partial {text}`, `final {text, latencyMs}`, `error {kind, fatal, message}`, `session_end`. Error kinds match LLD §6.2: `auth`, `quota`, `rateLimit`, `server`, `noNetwork`, `aborted`. |
| `POST /plan` | `{lang, transcript, categories:[{id, names[]}]}` → `{categoryIds, minutes, confident}`. Claude Haiku 5.5; on refusal/timeout the phone shows category buttons. |
| `POST /voice-token` | Wispr Flow: returns 501 until Wispr access is approved. |
| `POST /dev/tts`, `/dev/stt`, `/dev/translit` | Test and content-studio helpers only. Turn off with `CHIKUU_DEV_ROUTES=0`. |

## Relay and web TV
The Samsung TV runs the TV app as a web page and cannot listen for a socket, so the phone and the TV both dial in
to the server and it passes messages between them. No token: the phone gets in with the 4-digit code the TV shows.

**Relay protocol v1** — WebSocket `/relay` (code in `src/relay.mjs`). Control frames are JSON with a `"relay"` key;
every other text frame (a Chikuu packet `{"v":1,"t","id","body"}`) is passed on unchanged, at most 16 KB.

| Who | Connects / gets |
|---|---|
| TV | `GET /relay?role=tv&id=<tvId>` (tvId: 8–32 of `A–Z a–z 0–9 _ -`) → `{"relay":"code","code":"1234"}`. The code is unique among connected TVs and lasts as long as this socket. A new socket with the same id replaces the old one (old gets `{"relay":"replaced"}`, close 4409) and keeps the code. |
| Phone | `GET /relay?role=phone&code=1234` (first time) or `?role=phone&id=<tvId>` (reconnect) → `{"relay":"joined","id","code"}`; the TV gets `{"relay":"phone-joined"}`. Failure: `{"relay":"error","reason":"no-tv"\|"bad-request"\|"slow-down"}`, then close 4404 / 4400 / 4429. |
| One phone per TV | A new phone replaces the old one: old gets `{"relay":"replaced"}`, close 4409. |
| Leaving | Phone closes → TV gets `{"relay":"phone-left"}`. TV closes (or is replaced) → phone gets `{"relay":"tv-left"}`, then close 1000. |
| Limits | Frames before the other side is there are dropped. Binary frame → close 1003; frame over 16 KB → close 1009. Per client IP (first `X-Forwarded-For` hop, else the socket address): 10 failed phone joins per 10 minutes, 20 TV connections per minute, then `slow-down`. WebSocket ping every 20 s; dead sockets are dropped. |

Logs show one line per connect / join / leave with the role and a short hash of the TV id: never the code or
message contents.

**Web TV** — `GET /tv/` serves the TV app's Flutter web build (no token), from `TV_WEB_DIR` (default
`apps/tv/build/web` in this repo). Build it with `--base-href /tv/`. If the folder is missing, `/tv/` answers 404.
Files are sent with `Cache-Control: no-cache` and an ETag, so a new build shows up on the next load.

**Deploying:** the reverse proxy must pass WebSocket upgrades on `/relay` (exactly as for `/stt-proxy`) and should
set `X-Forwarded-For`; without a proxy in front, a client can fake that header and dodge the per-IP limits.

## Privacy
The server never logs transcripts, audio, keys or names: only timings, counts and error codes. Audio passes through in memory and is never saved.

## Later
These handlers use plain web-standard code so they can move to Supabase Edge Functions (Mumbai region) with anonymous sign-in instead of the dev token (LLD §12).
