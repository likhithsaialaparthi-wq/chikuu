You're continuing **Chikuu** (renamed from Nestham), a hackathon project ("India Runs on Voice", Scaler × Wispr Flow). The design is finished and has been reviewed twice by independent experts. **Backend built (28 Nov):** `chikuu/server`, a local Node server with the Sarvam speech relay, the Claude plan helper, shell tools and 25 passing tests (see `chikuu/server/README.md`). **The phone and TV apps are not started.** **Deadline: Sunday 29 Nov 2026, night (IST).** Feature freeze 18:00 Sunday; follow the hour-by-hour schedule and cut list in `04-BUILD-PLAN.md`.

**Product:** a voice-first friend for children aged 3–8 in Telugu and Hindi, with English mixed in. The child talks; friends on the TV answer.
- No camera, no emotion detection, no scoring of behaviour, no open chat, no ads.
- Never say "wrong".
- Stories are pre-written and approved.
- Store as little as possible, on the phone only, with parental consent.

**Demo slice (the only thing that must work):**
1. Consent.
2. The parent says "Today, fruits" (Wispr Flow, live on screen) and confirms.
3. Pair the TV by 4-digit code.
4. One sibling + one bunny hop in.
5. Repeat after me with 5 Telugu words, hold-to-talk:
   - kind retries; after three tries, "good try" and move on;
   - words missed twice go on the needs-practice list.
6. Summary, spoken and written.
7. Goodnight.
8. Then the same 5 words in Hindi.

Everything else is a static screen.

**Architecture (decided):**
- **Phone = brain and voice.** Flutter, Android.
  - Speech goes through `SpeechProvider`, an event stream with these adapters:
    - `sarvam` (`saaras:v4` codemix, one WebSocket per turn via the `stt-proxy` Edge Function) for the child;
    - `wispr` for the parent;
    - `device` as the fallback;
    - `fake` for tests.
  - Word matching runs on the phone: transliteration plus a phonetic key, with collision checks.
  - One state-machine file; the TV link is a flag, not a state.
  - The phone plays pre-made Sarvam `bulbul:v4-flash` audio. The mic is closed while it speaks and for 500 ms after.
- **TV = silent stage.** Flutter, Google TV.
  - A puppet engine: one Gemini master image per character, with vector mouths, lids and brows, pose crossfades and spring ears.
  - Lip-sync from viseme tracks plus loudness, timed by clock sync. The mouth leads the voice by up to 40 ms.
- **Link:** NSD discovery or typed IP:port, a WebSocket on the TV, the 4-digit code gives a token. JSON packets, no acks: heartbeat → reconnect → snapshot.
- **Cloud:** Supabase Edge Functions only (Mumbai region): `voice-token`, `stt-proxy`, `plan`.
  - `plan` uses Claude Haiku 5.5 with thinking disabled; it's the only live Claude call.
  - All data stays on the phone (SQLite).
  - Keys are never on any device.

**Read in this order:**
1. `08-LOW-LEVEL-DESIGN.md` v2: code from this.
2. `04-BUILD-PLAN.md` v4: tasks, model tags, "done when" checks, critical path, cut order.
3. `02-ARCHITECTURE.md`, section 0 only (the v4 decisions).
4. `06-VOICE-MODEL-CHECK.md` and `07-AI-MODEL-PLAN.md`.
5. `09-REVIEW-LOG.md`: why things changed.

`03-screens.html` and `chikuu-live.js` are the visual spec; the Telugu lip-sync rule to port to Dart is in `chikuu-live.js`.

**Start with Block 0:**
- the voice regression set and the Sarvam/Wispr/device accuracy test;
- Flutter on the TV (frame time);
- the phone↔TV ping;
- the phone's audio delay;
- the vendor checks: Sarvam flush/tokens, Supabase WebSocket limits.

**Waiting on the user:** a folder for the code, master character images from Gemini, sibling names, API keys (Sarvam, Anthropic, Supabase; Wispr approval), and Telugu and Hindi native speakers.
