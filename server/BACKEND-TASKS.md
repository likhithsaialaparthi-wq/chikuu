# Chikuu backend: task plan (from `08-LOW-LEVEL-DESIGN.md` §6, §12, §13, §19, §21)

The backend is a small Node server you run on the laptop. It uses only web-standard request/response code, so the same handlers can move to Supabase Edge Functions later (LLD §12) without rewriting the logic.

| # | Task | LLD | Done when | Status |
|---|---|---|---|---|
| S1 | Server skeleton: config from `.env`, JSON errors `{error:{code,message}}`, bearer-token auth, rate limit, privacy-safe logs | §12, §19, §21 | Tests pass for auth, rate limit and errors | ✓ |
| S2 | Sarvam client: speech-to-text, text-to-speech, transliterate, realtime URL; error mapping (auth / quota / rate_limit / timeout / upstream) | §6.3 | Tests against a fake Sarvam pass | ✓ |
| S3 | **`stt-proxy`**: one WebSocket per turn. The phone sends raw PCM and `start` / `finish` / `cancel`. The server relays to Sarvam realtime (`saaras:v4`, codemix, manual end-of-speech for hold-to-talk, `keyterms` hints) and sends back simple events: `ready`, `speech_start`, `partial`, `final` (with latency), `error` (with kind), `session_end` | §6.1–6.3, §12 | Tests: correct Sarvam messages and order, events mapped, auth/lang refusals, upstream key failure → `error kind auth` | ✓ |
| S4 | **`plan`**: Claude Haiku 5.5, thinking off, effort low, one fixed schema, 1.8 s timeout, no retries; unknown ids removed; refusal / timeout → fallback | §13.1 | Tests with a fake Claude pass | ✓ |
| S5 | `voice-token` (Wispr): returns `not_configured` until Wispr access and the exact token API are confirmed | §12, §22 | Returns 501 with a clear message | ✓ (stub) |
| S6 | Dev-only routes for testing and the content studio: `/dev/tts`, `/dev/stt`, `/dev/translit` (turn off with `CHIKUU_DEV_ROUTES=0`) | §15 | Tests pass | ✓ |
| S7 | Shell tools + `.cmd` launchers: setup, start, check (end-to-end), say, hear, stream, plan, test | — | `check.cmd` passes with your keys | needs your keys |
| S8 | Later: port the handlers to Supabase Edge Functions (Mumbai), with anonymous sign-in instead of the dev token | §12 | — | after the demo slice works |

**Not in the backend (by design):** word matching, the state machine and the turn rules run on the phone (LLD §7–9), so they work with no network.
