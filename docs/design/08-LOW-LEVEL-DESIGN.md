# Chikuu: low-level design v2

*28 Nov 2026. Builds on `02-ARCHITECTURE.md` v4 (section 0 wins over older sections). v2 applies the expert review of v1 (`09-REVIEW-LOG.md`, review 2). This document is precise enough to code from. **UNCONFIRMED** marks anything not yet checked against a vendor's current docs: check it before coding that part. Never invent an endpoint or a key.*

**Demo scope in this document:** sections 1–12 and 14–21 are the demo. Section 13 (Claude) is the parent-plan fallback only. **Story tidy, live TTS and the `judge` are Tier 2** (after the demo); their specs stay in 13.4 so nothing is lost.

Contents: 1 Repo · 2 Protocol · 3 Pairing · 4 Clock sync and lip-sync · 5 Mic gate · 6 Speech · 7 Matching · 8 State machine · 9 Turn logic · 10 Parent plan · 11 Levels and summary · 12 Edge Functions · 13 Claude · 14 Data · 15 Content formats · 16 Puppet engine · 17 TV app · 18 Errors · 19 Logging and privacy · 20 Tests · 21 Config · 22 Open items

---

## 1. Repo layout
```
chikuu/
  apps/phone/lib/
    main.dart, app/ (router, theme, strings loader)
    parent/  consent_screen, plan_screen, pairing_screen, controls_screen, summary_screen, calibrate_screen
    child/   child_mic_screen          (hold-to-talk button, small friend, skip, two pictures)
    session/ session_machine.dart      (ALL transitions, one table)
             session_director.dart     (who says which line; owns the TV-link flag)
             turn_logic.dart, timers.dart, turn_log.dart
    speech/  speech_provider.dart, voice_out.dart, mic_gate.dart, vad.dart, pcm_ring.dart
             adapters/ sarvam.dart, wispr.dart, device.dart, fake.dart
    match/   match.dart, phonetic_key.dart, translit_te.dart, translit_hi.dart
    plan/    plan_parser.dart
    link/    discovery.dart, tv_link.dart, clock_sync.dart, cue_scheduler.dart
    store/   db.dart (drift)
    cloud/   edge_client.dart
  apps/tv/lib/
    main.dart, link_server.dart, pairing_view.dart, stage/ (stage.dart, scenes/), pack_cache.dart, watchdog.dart
  packages/chikuu_core/lib/
    protocol/ packets.dart, codec.dart
    puppet/   rig.dart, puppet_painter.dart, mouth.dart, lids.dart, springs.dart, poses.dart, viseme.dart
    content/  word.dart, line.dart, category.dart, manifest.dart
    text/     syllables_te.dart, syllables_hi.dart
  supabase/functions/ voice-token, stt-proxy, plan, _shared/          (Tier 2: judge, tidy, tts-live)
  studio/ (Python) build_pack.py, tts_build.py, visemes.py, aliases.py, keys_and_collisions.py, wav_regression.py
  content/ words.json, categories.json, te/ (lines.json, ui.json, *.txt lists), hi/, en/, images/
  test/fixtures/ transcripts.json, wav/ (consented recordings; never in a public repo)
```

---

## 2. Phone ↔ TV protocol (`chikuu_core/protocol`)

### 2.1 Envelope
One JSON text frame per message:
```json
{"v":1, "t":"cue", "id":"c7f2-42", "body":{...}}
```
- `v`: protocol version. The TV accepts only `v == 1`. Otherwise it replies `error{code:"version"}`, shows "Please update the Chikuu app" and closes the socket.
- `t`: packet type. Unknown types are logged and ignored.
- `id`: `<connectionId>-<counter>`. `connectionId` is 4 random hex characters, new on every connection, so ids never repeat after a reconnect.
- Max frame 16 KB, UTF-8 JSON.
- **No acks or resends.** WebSocket runs over TCP, so frames arrive in order or the socket dies. Recovery is: heartbeat → reconnect → `snapshot` (2.3).

### 2.2 Packet types
| `t` | Dir | `body` |
|---|---|---|
| `hello` | P→T | `{app:"phone", proto:1, token?:string, phoneId:string}` |
| `welcome` | T→P | `{tvId, tvName, bootId, packs:[{pack,version}], screen:{w,h}}`. `bootId` changes when the TV app restarts. |
| `pair.required` | T→P | `{}`. The TV now shows the code overlay. |
| `pair` | P→T | `{code:"4729"}` |
| `pair.ok` | T→P | `{token}` (128-bit, base64url) |
| `pair.fail` | T→P | `{triesLeft, cooldownSec}` |
| `unpair` | P→T | `{}`. The TV deletes this phone's token. |
| `clock` / `clock.r` | P→T / T→P | `{t0}` / `{t0, tv}` (monotonic ms) |
| `packs.need` / `packs.ready` | P→T / T→P | `{packs:[{pack,version}]}` / `{packs, missing:[...]}` |
| `scene` | P→T | `{scene:"pairing"\|"waiting"\|"tv-room"\|"card"\|"two-choice"\|"summary"\|"goodnight", cast:[actor], look}` |
| `cue` | P→T | `{cueId, actor, lineId, at, durMs, pose?, face?, caption?:{text,lang}, card?:wordId}` |
| `cue.started` | P→T | `{cueId, at}`: the measured start on the TV clock |
| `line.done` | P→T | `{cueId}` |
| `card` | P→T | `{show:wordId\|null, mode:"one"\|"two", choices?:[wordId,wordId]}` |
| `listen` | P→T | `{on:bool, who:actor}` |
| `level` | P→T | `{v:0..1}`, at most 15 per second while listening |
| `react` | P→T | `{actor, kind:"cheer"\|"giggle"\|"nod"\|"gasp"\|"think"\|"yawn"}` |
| `tap` | T→P | `{wordId}`: a choice picked with the TV remote |
| `snapshot` | P→T | `{scene, cast, look, card, caption, paused, cue?:<the cue in progress>}` |
| `pause` / `resume` | P→T | `{}` |
| `end` | P→T | `{reason:"done"\|"timeUp"\|"parent"}` |
| `beat` | both | `{}` every 1 s |
| `error` | both | `{code, msg}` |

### 2.3 Liveness and reconnect
- `beat` every 1 s both ways. **3 missed beats** = link lost.
- Link lost → the phone sets **`tvLinked = false`** (a flag, not a session state; see 8.4) and retries the connection every 2 s.
- On reconnect: `hello` → `welcome`. If `bootId` changed, re-run the clock burst (the TV clock restarted). Then send `snapshot` (it includes the cue in progress, so the TV joins mid-line).

---

## 3. Pairing and connection

### 3.1 TV start-up
1. Start the WebSocket server on port **47800** (if busy, any free port), path `/ws`.
2. Register NSD `_chikuu._tcp`, name `Chikuu TV-<last 4 of tvId>`, TXT `proto=1`.
3. With no tokens stored, show the pairing view: a 4-digit code (secure random, 1000–9999) and the **IP:port in large text**. There is no QR code, because phone scanning would need the camera and the consent says "no camera".
4. The code lasts **10 minutes**. After **5 wrong tries** → 30 s cooldown, then a new code.
5. Hold a **wakelock** and a **Wi-Fi low-latency lock**, and stay in the foreground.

### 3.2 Phone connect
```
acquire Wi-Fi multicast lock → discover NSD for 5 s ─found─▶ list TVs (auto-pick the last one) → release lock
                                                     └none─▶ "Type the numbers on your TV" (IP:port)
connect ws://ip:port/ws → hello{token?}
   welcome        → connected
   pair.required  → TV shows the code overlay; phone asks the parent → pair{code}
                    pair.ok{token}         → store in flutter_secure_storage → connected
                    pair.fail{n, cooldown} → "Not quite, n tries left" (or "wait 30 s")
```
- The TV keeps up to 5 tokens (oldest dropped). "Forget this TV" on the phone sends `unpair`, then deletes the token. "Reset pairing" on the TV clears all tokens.
- **Security note:** plain `ws://` on the home network with a bearer token. Fine for a demo on your own router; `wss` goes on the roadmap.

### 3.3 After connecting
1. Clock burst (4.1).
2. `packs.need` → `packs.ready` (max 30 s, progress bar on the TV).
3. Calibration if this phone has none stored (4.4).

---

## 4. Clock sync, cue scheduling, lip-sync (phone speaks, TV silent)

### 4.1 Clock sync
- Both sides use a **monotonic** ms clock (a `Stopwatch` started at app launch). Never wall time.
- **Burst** on every `welcome`: 8 × `clock{t0}`, 50 ms apart. Per reply: `rtt = t1 − t0`, `offset = tv − (t0 + t1)/2`.
- **Offset = the sample with the lowest rtt in a window of the last 6 samples.** No rtt cut-off: if every rtt is high, the lowest one is still used and the link is marked `clockPoor` (debug overlay).
- One refresh sample every 10 s, so drift (~50 ppm ≈ 45 ms per 15 min) is corrected.
- Both apps take a Wi-Fi low-latency lock while connected (Wi-Fi power-save adds RTT).

### 4.2 Speaking a line (phone, `cue_scheduler.dart`)
Definitions:
- `startLag`: how late sound really leaves the speaker after we call `play()`. It is a **rolling median of the last 10 measured lags**, seeded with the calibration value (4.4).
- `outDelay`: the time from the player's position moving to the sound leaving the speaker (from calibration).
```
prepare(lineId)                     // during the previous line: load into the idle player (two players, ping-pong)
startAt = nowPhone + 150 ms
send cue{cueId, at: startAt + startLag + offset, lineId, durMs, ...}
at startAt: player.play()
on first position > 0:  realStart = now − position + outDelay        // when sound actually leaves the speaker
                        lag = realStart − startAt → add to the startLag median
                        if |realStart − (startAt + startLag)| > 20 ms → send cue.started{cueId, at: realStart + offset}
on completed → send line.done{cueId}; micGate.closeUntil(now + 500 ms)
```

### 4.3 Mouth timing (TV)
- Mouth time `m = now − (at − 40 ms)`: the mouth leads the voice by up to 40 ms and never trails it. People notice voice-before-picture at about 45 ms; voice after picture is tolerated up to about 125 ms.
- On `cue.started`, move `at` to the new value, easing over 3 frames (no visible jump).
- If `now > at` when a cue arrives, start at `m = now − at` (join mid-line).
- At `m ≥ durMs` or on `line.done`, close the mouth over 80 ms.
- Mouth shape: the viseme track sampled at `m`, with the opening scaled by the loudness envelope (15.4).

### 4.4 Calibration (`calibrate_screen`)
1. **Automatic estimate:** the phone plays a 1 kHz, 30 ms beep with the same player type and records with the mic. Find the beep onset **by sample index** (the first sample where the 1 kHz energy crosses a threshold). Then `outDelay = onsetTime − positionMovedTime − micInputLatency`, where `micInputLatency` comes from Android's reported input latency, or 20 ms if unknown. Median of 5 runs. This seeds `outDelay` and `startLag`.
2. **Manual nudge:** the TV shows Surya saying "pa-pa-pa" (sharp closed-lip shapes) while the phone speaks it. The parent moves a slider (±10 ms steps, −100…+100 ms) until it looks right. Tune it once with the 240 fps film check (20).
3. Store per phone. Bluetooth audio route → warning: "Use the phone speaker", then recalibrate.

---

## 5. Microphone gate (`mic_gate.dart`)
- `closed` whenever any line is playing, and until 500 ms after `line.done`.
- **Any line that must play while listening** (for example "Take your time") first calls `cancel()` on the active listen. It then plays the line, and starts a **new** listen once the gate reopens. The onset timers keep their original start (they are not reset).
- **Hold-to-talk:**
  - A press counts only if it **began after the gate opened**. A finger still down from the previous turn is ignored until it is lifted.
  - Presses shorter than 300 ms are ignored: no event, not a try.
  - Pressing while the gate is closed → the button wobbles ("Wait for Surya to finish").
  - While the button is down, the `onset5s` prompt is suppressed.
- Unit tests prove that `listen()` is never active during any `VoiceOut.play()`.

---

## 6. Speech (`speech/`)

### 6.1 Interfaces
```dart
enum ListenMode { holdToTalk, handsFree }
enum SpeechErrorKind { noNetwork, auth, quota, server, rateLimit, unsupportedLang, noSpeech, aborted }

class ListenRequest {
  final String turnId;          // every event carries it; the machine drops events from old turns
  final String lang;            // 'te-IN' | 'hi-IN' | 'en-IN'
  final List<String> hints;     // expected word + aliases (used where the provider supports hints)
  final ListenMode mode;
  final Duration eosSilence;    // 1.2 s, hands-free only
}
class Alt { final String text; final double? conf; }

sealed class SpeechEvent { String get turnId; }
// SpeechStart, Level(v 0..1), Partial(alts), Final(alts), SpeechError(kind, detail)

abstract class SpeechProvider {
  String get id;                                // 'sarvam' | 'wispr' | 'device' | 'fake'
  Set<String> get langs;
  bool get usesRecordMic;                       // true for sarvam/wispr (PCM ring replay possible)
  Future<void> prepare(String lang);            // open the socket / fetch a token while the prompt plays
  Stream<SpeechEvent> listen(ListenRequest r);  // ends with exactly one Final or one SpeechError
  Future<void> finish();                        // hold-to-talk release: flush, then Final
  Future<void> cancel();                        // stop; emits SpeechError(aborted), which the machine ignores
}

abstract class VoiceOut {
  Future<void> prepare(String lineId);
  Future<PlayHandle> play(String lineId, {required int startAtMs});
  Future<void> stop();
}
```
- **The director owns all timers** (8.3). Providers don't run their own max-length timers; they only do end-of-speech in hands-free mode.
- **Hold-to-talk:** `SpeechStart` is emitted at button-down, and the 8 s limit runs from the press. Release → `finish()`.
- **Hands-free:** the VAD emits `SpeechStart`.

### 6.2 Error handling
| Kind | Meaning | Machine reaction |
|---|---|---|
| `noNetwork`, `auth`, `quota`, `server` | provider unusable | **switch provider** for the rest of the session; replay this turn's audio (6.4) |
| `rateLimit`, `unsupportedLang` | provider unusable for this request | switch provider for this turn only |
| `noSpeech` | nothing heard | band `empty` |
| `aborted` | we cancelled it ourselves | ignored |

### 6.3 Adapters
| Adapter | Transport | Settings | Status |
|---|---|---|---|
| `sarvam` (child, main) | **One WebSocket per turn** through the `stt-proxy` Edge Function, opened in `prepare()` while the prompt plays; no audio is sent until the gate opens | `saaras:v4`, `language_code` te-IN/hi-IN, `mode=codemix`, `stream_type=fast` | CONFIRMED in docs (28 Nov): `wss://api.sarvam.ai/speech-to-text-realtime/ws`, auth header `API-SUBSCRIPTION-KEY` (so the proxy is required: **no client tokens exist**). Query: `language_code`, `model`, `mode`, `stream_type`, **`keyterms`** (hints, max 50), `endpointing` (`vad` or `manual`), `sample_rate=16000`, `encoding=linear16`. Client events: `audio_input` (base64), `speech_start`/`speech_end`/**`flush`** (manual endpointing), `end`, `ping`. Server events: `session.begin`, `vad.speech_start`, `vad.speech_end`, `transcript.partial`, `transcript.final` (`text`), `error`, `session.end`. **Hold-to-talk uses `endpointing=manual`:** button-down → `speech_start`; release → `speech_end` + `flush` (no silent-PCM trick needed). Hands-free uses `endpointing=vad` with `silence_duration_ms=1200`. |
| `wispr` (parent, main) | WebSocket `client_ws` with a client token from `voice-token` | `language` = the parent's language, `context.dictionary_context` = category names | CONFIRMED: endpoints, tokens, dictionary context. **UNCONFIRMED:** Telugu/Hindi; org approval. English and code-mixed English are the safe demo path. |
| `device` (fallback) | Android `SpeechRecognizer` via `speech_to_text` | `localeId te_IN`/`hi_IN`, partials on, all alternatives | Can't share the mic with `record`, so levels come from its `soundLevel` callback. It may end the turn **before the button is released**: accept that `Final` and ignore the later release. Its start/stop beeps fall inside the mic window (ignored by the gate). Its audio goes to Google, so **the consent screen names Google**. Telugu depends on the phone. |
| `fake` | none | scripted events with delays | tests and rehearsals |

**Google `chirp_3` is cut for the weekend**: its streaming is gRPC, which is hard to relay through Edge Functions.

### 6.4 Audio capture and replay
- `record` package: PCM16, 16 kHz, mono, 100 ms frames. `Level` = frame RMS mapped −50…−10 dBFS → 0…1, at most 15 `level` packets per second.
- **PCM ring** (`pcm_ring.dart`): this turn's audio in memory (max 8 s), wiped at turn end. On a provider switch mid-turn, the ring is replayed to the next `record`-based adapter. If the next adapter is `device`, the friend plays "Say it once more!" instead, and that doesn't count as a try.
- **Hands-free VAD:** `floor = min(median RMS of the first 300 ms, −50 dBFS)`. Speech starts after 3 frames above floor + 12 dB; it ends after `eosSilence` below floor + 6 dB.

---

## 7. Word matching (`match/`)

### 7.1 Interface
```dart
MatchResult match({required List<Alt> alts, required Word target, required List<Word> sessionWords, required AgeBand age});
class MatchResult { Band band; String? heardSpan; int distance; }
enum Band { high, medium, close, none, empty }
```

### 7.2 Steps
1. **Normalise** each alt: NFC, lower case, strip punctuation and digits, collapse spaces. Empty → `empty`.
2. **Tokenise** on spaces. Call the token count `n`.
3. **Transliterate** script tokens to roman (7.3). Latin tokens pass through.
4. **Spans:** every run of 1–3 adjacent tokens, plus the whole alt when `n ≤ 4`. A span's key is its tokens' keys joined with **`|`** (a separator: no vowel merging across it). When comparing, `|` is deleted, so `e|nu|gu` compares as `enugu`, but `amma|idi` never becomes `ammedi`.
5. If `n > 4`, only **exact** single-token key matches count.
6. For each span and each target **alias key** (precomputed at build time; multi-word aliases are stored without spaces): `d` = Levenshtein distance. `allowed` uses the **alias key's** length `L`: `0` if `L ≤ 3`, else `floor(0.4 × L)`.
7. Best (lowest `d`) over all alts, spans and aliases:
   - `d == 0` → **high**
   - `d ≤ allowed` → **medium**
   - `d ≤ allowed + 1` → **close**
   - else → **none**
8. **Age 3–5 guard:** a `medium` counts as medium only if `L ≥ 5` **and** the span's first letter equals the alias key's first letter. Otherwise it becomes `close`.
9. **Collision guard:** using the **same span** that gave the best match, if another session word's alias key has a **strictly smaller** `d`, the result is `none`. A tie goes to the target.
10. **Confidence:** if the recogniser gave a confidence below 0.4, `high` becomes `medium`. Missing confidence changes nothing.

### 7.3 Transliteration tables (on the phone, no network)
- **Telugu** (U+0C00–0C7F) and **Devanagari** (U+0900–097F) → ASCII roman:
  - Each consonant takes an inherent `a`, unless a vowel sign or virama follows.
  - Vowel signs replace the `a`. Long vowels are written doubled (`aa ii uu ee oo`).
  - `ఐ/ऐ` → `ai`, `ఔ/औ` → `au` (these two letters only, never a vowel *sequence*).
  - Retroflex and dental consonants are written the same (`t d n l`).
- **Anusvara** (ం / ं) → `n`, but `m` before p/b/m. **Chandrabindu** (ँ) → `n`. **Visarga** → dropped. **Nukta**: ड़/ढ़ → `r`, क़ → `k`, ज़ → `j`, फ़ → `f`. **ऑ** → `o`. **ఞ/ఙ** → `n`.
- **Devanagari schwa:** drop the word-final inherent `a`. At build time, aliases also get a **second key with medial schwas dropped** (मछली → `macli` and `macali`).
- Aliases are transliterated at build time with the same tables and cross-checked against Sarvam's transliterate API. Differences are printed for a person to check.

### 7.4 Phonetic key (`phonetic_key.dart`), applied in this order
1. `ch → C` (a placeholder), then `c → k`, then `C → c`.
2. `ph → f`; then drop `h` after `k g c j t d p b` (aspiration).
3. `sh → s`; `z → j`; `w → v`; `q → k`; `x → ks`.
4. Long vowels: `aa → a, ii → i, ee → e, uu → u, oo → o`. The letter-pairs `ai`/`au` from step 7.3 → `e`/`o`. (Vowel sequences across a `|` are never merged.)
5. Double letters → single.
6. A word-initial `ye` → `e` ("yenugu" → `enugu`).
7. Drop a word-final `y` after a vowel (`gaay` → `ga`), and a final `a` if the key is longer than 3 letters.

### 7.5 Test vectors (unit tests; more in `test/fixtures/transcripts.json`)
| Heard | Target (session also has) | Expected |
|---|---|---|
| `enugu` / `ఏనుగు` / `enugulu` | elephant te | high |
| `elephant ante enugu` / `ఎలిఫెంట్ అంటే ఏనుగు` | elephant te | high |
| `e nu gu` | elephant te | high (3-token span) |
| `yenugu` | elephant te | high |
| `enuku` | elephant te, age 6–8 | medium |
| `haathi` / `hathi` / `हाथी` | elephant hi | high |
| `machli` / `मछली` | fish hi | high (medial-schwa key) |
| `bandar` / `बंदर` | monkey hi | high |
| `gai` / `गाय` | cow hi | high (`gai` is listed as an alias: Latin vowel pairs are never merged) |
| `cat` | cat en | high (`c→k` both sides) |
| `pilli` | cat te (dog) | high |
| `kukka` | cat te (dog) | none (collision: dog is better) |
| `amma idi` | mango te, age 3–5 | not medium (separator stops `ammedi`) |
| `mamidi pandu` | mango te | high |
| `` | any | empty |
| `I want to go to the park now please` | elephant | none (more than 4 tokens, no exact key) |

### 7.6 Build-time collision check
Across **all** words (not only 5): no two words may have alias keys within `allowed + 1` of each other. The build fails and names the pair.

---

## 8. Session state machine (`session_machine.dart`)

### 8.1 States
`idle · consent · plan · connecting · greeting · wordPrompt · listening · evaluating · feedback · confirm · choice · summary · goodnight · paused`
- **Turn states:** `wordPrompt · listening · evaluating · feedback · confirm · choice`.
- **Active states:** `greeting` plus the turn states.

### 8.2 Event hygiene
- Every `listen()` has a `turnId`. The machine **drops** any speech event whose `turnId` isn't current.
- Every timer carries the **state epoch** (a counter bumped on every transition) and is dropped when it fires if the epoch has changed.
- **Early accept** (a `high` on a `Partial`) → `cancel()` (not `finish()`), and the late `Final` is dropped by `turnId`.

### 8.3 Transition table (the only place transitions are defined)
| From | Event | Guard | To | Actions |
|---|---|---|---|---|
| idle | `startTapped` | no consent | consent | — |
| idle | `startTapped` | consent ok | plan | — |
| consent | `consentAccepted` | — | plan | write consent row |
| plan | `planConfirmed` | — | connecting | store the plan; `sessionEnd = now + min(planMinutes, dailyRemaining)` |
| connecting | `tvReady` | packs ready | greeting | `scene tv-room`, hop-in |
| connecting | `tvTimeout` (30 s) | — | connecting | "Find your TV" help; button "Play on phone only" → greeting with `tvLinked=false` |
| greeting | `linesDone` | — | wordPrompt | word index 0 |
| wordPrompt | `linesDone` | — | listening | new `turnId`, gate opens, onset timers start |
| listening | `partialHigh` | — | evaluating | `cancel()` |
| listening | `final` | — | evaluating | — |
| listening | `onset5s` | button not down | listening | cancel → play "Take your time" → new listen (timers keep running) |
| listening | `onset10s` | — | listening | show skip; friend: "Shall we try another one?" |
| listening | `onset20s` | — | feedback | result `skipped` (kind auto-skip) |
| listening | `skipTapped` | — | feedback | result `skipped` |
| listening | `speechError` | see 6.2 | listening / evaluating(empty) / choice | switch / empty / no providers left → two pictures |
| evaluating | `band` | see section 9 | feedback / confirm / choice / wordPrompt | — |
| confirm | `yes` or target high/medium | — | feedback | accept |
| confirm | `no` / `tap other` | — | wordPrompt | counts as a miss |
| confirm | `confirmTimeout` (8 s) | — | wordPrompt | not a try |
| choice | `tapCorrect` / `tapOther` | — | feedback | `helped` / `notYet` (the friend shows the right one) |
| choice | `choiceTimeout` (15 s) | — | feedback | the friend says the word; `notYet` |
| feedback | `linesDone` | more words, before `sessionEnd` | wordPrompt | next word |
| feedback | `linesDone` | no more words, or past `sessionEnd` | summary | "Time to rest!" if past `sessionEnd` |
| summary | `linesDone` | — | goodnight | — |
| goodnight | `linesDone` | — | idle | `end`, save |
| *active* | `pauseTapped` | — | paused | stop VoiceOut, `cancel()` the listen, freeze the onset timers, send `pause` |
| paused | `resumeTapped` | — | wordPrompt | current word, or the next word if its result is already recorded; send `resume` |
| *active* | `tvLost2min` | `tvLinked == false` for 2 min | summary | summary on the phone only |

**The time limit is checked only at turn boundaries** (the `feedback → …` rows). A child is never cut off mid-word.

### 8.4 TV link flag (not a state)
- `tvLinked = false` → the director **finishes the current turn**, then holds at the next line boundary (no new lines), with the phone showing "Waiting for the TV…".
- `tvLinked = true` again → `snapshot` → carry on.
- After 2 min unlinked → `tvLost2min` (row above).
- Pause and TV loss don't share any memory: there is no "remembered state".

### 8.5 Timers (all owned by `timers.dart`)
| Timer | Starts | Value | Event |
|---|---|---|---|
| onset prompt / skip / auto-skip | gate opens for this word (not reset by re-listens) | 5 s / 10 s / 20 s | `onset5s` / `onset10s` / `onset20s` |
| max utterance | `SpeechStart` (button-down or VAD) | 8 s | `finish()` |
| confirm | entering `confirm` | 8 s | `confirmTimeout` |
| choice | entering `choice` | 15 s | `choiceTimeout` |
| session end | `planConfirmed` | `min(planMinutes, dailyRemaining)` | checked at turn boundaries |
| TV lost | `tvLinked → false` | 2 min | `tvLost2min` |

The onset timers stop at `SpeechStart` and restart at the next word.

---

## 9. "Repeat after me" turn logic (`turn_logic.dart`)
Per word: `tries` (attempts with speech, max 3), `misses`, `emptyRetryUsed`.
- **Attempt:** a turn with band other than `empty`.
- **Miss:** an attempt with band `close` or `none`, or a `no` in `confirm`.

| Band | Age 3–5 | Age 6–8 |
|---|---|---|
| high | accept: cheer, card pops | accept |
| medium | accept, and the friend says the word back ("ఏనుగు! Yes!") | `confirm`: "Did you say *ఏనుగు*?" with the picture. Yes words: `avunu, haa, haan, yes, ha, ok, sare`. Saying the target word counts as yes. |
| close / none | miss: the friend says the word again, "Try again, I'm here." | same |
| empty | first time: "I couldn't hear you, say it again" (not a try). Second time → `choice`. | same |

- After a miss with `tries < 3` → back to `wordPrompt` with the short prompt (the word said once, slowly).
- After **3 tries** → "That was a good try, let's do another" → result `notYet` → next word.
- `choice` shows two pictures: the target and one other session word, on a random side. A tap on the phone or with the TV remote.
- **Never "wrong":** a build check fails if any line contains a word whose key **starts with** a key in `banned_feedback.txt` (catches inflections like తప్పుగా, తప్పులు, गलत).

Word results: `learned` · `helped` · `notYet` · `skipped`.
`needs_practice = misses ≥ 2 or result ∈ {helped, notYet}`.

---

## 10. Parent plan by voice (`plan_parser.dart`)
1. Listen with the parent order: `wispr`, then `sarvam`, then `device`. The live transcript shows with the provider badge ("Listening with Wispr Flow").
2. Normalise, transliterate and key (7.2–7.4).
3. Match category synonyms from `categories.json` (e.g. fruits: `fruits, fruit, pandlu, పండ్లు, phal, फल`). Minutes: a number followed by `min, minutes, nimishalu, minute`.
4. Found → **plan card:** "Today: Fruits: mango, banana, apple, grapes, guava · 15 min. Okay?" The 5 words come from the chosen categories, `needs_practice` words first.
5. Not found → `plan` Edge Function (Claude Haiku, section 13) → same card, marked "I think you meant…".
6. Still nothing → category buttons.
7. Confirm by tap or "yes / ok / avunu / sare / haan / theek hai". **A plan is never used without confirmation.**

---

## 11. Levels, results and the summary
**Level** (per child and language, 1–5, starting at 1): 3 accepted attempts in a row → +1; 2 missed attempts in a row → −1 (minimum 1). Both counters reset after a change. For the prototype it is recorded only.

**Summary** (fixed template from `ui.json` → `summary.*`):
```
Today we played for {minutes} minutes.
Words learned: {learned_list}.
Words to practise together: {needs_practice_list}.
Tries: {attempts}. Level: {level}.
Idea: say "{one_needs_practice_word}" together at dinner.
```
- **On screen:** the full text, with numbers.
- **Spoken:** fixed recorded phrases plus each word's audio, with no numbers and no nickname: "Today you learned… ఏనుగు… పిల్లి… Let's practise… మామిడి… together!"
- Empty lists have their own phrase.
- **Export JSON:** `{session, lang, minutes, level, words:[{id, result, tries, misses}], attempts}`. No transcripts, audio or nickname.

---

## 12. Edge Functions (Supabase, TypeScript, project region **Mumbai `ap-south-1`**)
- **Auth:** Supabase anonymous sign-in at first launch. The JWT goes in the `Authorization` header (for the WebSocket too), **never in a query string**.
- **Rate limit:** best effort, per function instance, in memory (no database).
- **Errors:** `{"error":{"code","message"}}` with codes `auth · rate_limit · bad_request · upstream · timeout · quota`.

| Function | Request | Response | Notes |
|---|---|---|---|
| `POST voice-token` | `{provider:"wispr"}` | `{token, expiresAt, wsUrl}` | Wispr token with `duration_secs` 900 |
| `WS stt-proxy` (query: `lang, mode, endpointing, keyterms, silence_ms`) | binary PCM frames + `{type:start\|finish\|cancel\|ping}` | **normalised events** (provider-neutral): `ready`, `speech_start`, `speech_end`, `partial{text}`, `final{text, latencyMs}`, `error{kind, fatal, message}`, `session_end` | **One connection per turn.** Holds no audio. Built and tested: `chikuu/server/src/stt_proxy.mjs`. |
| `POST plan` | `{lang, transcript, categories:[{id,names[]}]}` | `{categoryIds[], minutes, confident}` | Claude Haiku |

Client timeouts: voice-token 3 s (1 retry), plan 2 s (no retry).

---

## 13. Claude (inside Edge Functions, official `@anthropic-ai/sdk`)

### 13.1 Demo: `plan` only
- Model `claude-haiku-5-5`, `thinking: {type:"disabled"}` (allowed on Haiku 5.5 at effort high or below), `output_config: {effort:"low", format:{type:"json_schema", schema}}`, `max_tokens: 256`.
- SDK `timeout: 1.8 s`, `maxRetries: 0` (the client gives up at 2 s).
- **One fixed schema** (no per-request schema), so there's no schema compile on each call:
  `{categoryIds: string[], minutes: integer|null, confident: boolean}`. The server keeps only ids that exist in the request.
- `stop_reason` `refusal` or `max_tokens` → `{categoryIds: [], confident: false}` → category buttons.
- The prompts are tiny, so **prompt caching is not used** (they're below the minimum cacheable size).
- Log only: model, latency, tokens, number of categories returned.

### 13.2 What never goes to Claude
Audio, the child's speech in the demo, nicknames, or anything that identifies the family.

### 13.3 Why no `judge` in the demo
Repeat-after-me is a closed set; the rules in sections 7 and 9 decide everything. `judge` returns with Tier 2 activities (odd one out "why?", stories).

### 13.4 Tier 2 specs (kept, not built for the demo)
- **`judge`:** Haiku 5.5, thinking disabled, effort low, one fixed schema per language holding all reply ids; the server checks `replyId ∈ offered`; SDK timeout 1.2 s, `maxRetries 0`; rules fallback.
- **`tidy`** (own story): Sonnet 5.5, effort low, `fallbacks:"default"` (beta `server-side-fallback-2026-07-01`). Schema `{lines: string[], tags: string[], flagged: boolean, flagReason: string|null}`; line count (1–5) checked in code.
  - **Blocklist first:** any hit means Claude is not called and the story is flagged.
  - **Word check by phonetic key:** a line word passes if it equals a transcript key, or a transcript key of 3+ letters is its prefix and the rest is a case ending (`ki ni lo tho ku nu lu me se ko ne`), or it's a connective. Otherwise the raw transcript is used.
  - **Flagged** → not read back or drawn. The child hears "What a story! Let's show Amma later." The parent sees a calm note.
- **`tts-live`:** accepts only lines signed by `tidy` (HMAC with a server secret over `lang|text`).

---

## 14. Data (on the phone, Drift/SQLite; nothing in the cloud for the demo)
```sql
family        (id TEXT PK, lang TEXT, age_band TEXT, nickname TEXT, created_at INT)
consent       (id INTEGER PK, version TEXT, accepted_at INT, scopes TEXT)   -- scopes JSON, names the speech services (Sarvam, Wispr, Google)
settings      (key TEXT PK, value TEXT)  -- daily_limit_min, listen_mode, provider_order_child/parent, out_delay_ms, start_lag_ms, nudge_ms
tv            (tv_id TEXT PK, name TEXT, last_ip TEXT, last_port INT)       -- token in secure storage
session       (id TEXT PK, started_at INT, ended_at INT, lang TEXT, plan TEXT, level_end INT, end_reason TEXT)
attempt       (id INTEGER PK, session_id TEXT, word_id TEXT, try_no INT, band TEXT, provider TEXT,
               t_speech_start INT, t_first_partial INT, t_eos INT, t_final INT, t_decision INT, t_audio_start INT)  -- no transcript, no audio
word_result   (session_id TEXT, word_id TEXT, result TEXT, tries INT, misses INT, PRIMARY KEY(session_id, word_id))
word_progress (child_lang TEXT, word_id TEXT, learned INT, needs_practice INT, updated_at INT, PRIMARY KEY(child_lang, word_id))
level         (child_lang TEXT PK, level INT, streak_ok INT, streak_miss INT)
```
**Delete everything** → send `unpair` to the TV, then drop all tables, secure-storage tokens and calibration.

---

## 15. Content packs and file formats

### 15.1 Manifest
```json
{"pack":"te-core","version":3,"proto":1,
 "files":[{"path":"lines.json","sha256":"…","bytes":18233},{"path":"audio/te.word.elephant.mp3","sha256":"…","bytes":9120}],
 "requires":[{"pack":"cast-te-everyday","version":1}]}
```
- **Demo:** all packs are pre-installed in the APKs (`assets/packs/`). The phone has the audio; the TV has everything except `audio/`.
- A pack missing on the TV → cards-only scene, `packs.ready{missing}` → the phone shows "Friends are still unpacking…", and the session still runs.

### 15.2 `words.json`
```json
{"id":"elephant","image":"images/elephant.webp","categories":["animals"],
 "te":{"script":"ఏనుగు","roman":"enugu","aliases":["enugu","enugulu","yenugu","ఏనుగు","ఎలిఫెంట్"],"audio":"te.word.elephant"},
 "hi":{"script":"हाथी","roman":"haathi","aliases":["hathi","haathi","हाथी"],"audio":"hi.word.elephant"},
 "en":{"roman":"elephant","aliases":["elephant"]},
 "keys":["enugu","enugulu","elefant","hati"]}
```
`keys` is generated by `keys_and_collisions.py` and never edited by hand.

### 15.3 `lines.json` (per language)
```json
{"id":"te.rar.prompt","role":"tammudu","lang":"te","text":"{word}… {word}… ఇప్పుడు నువ్వు చెప్పు!",
 "audio":"te.rar.prompt.{wordId}","durMs":2840,"visemes":"te.rar.prompt.{wordId}.vis","tags":["prompt"]}
```
Lines with `{word}` are rendered at build time for every word. Lines have no nickname; friends say "my friend" (నేస్తమా / दोस्त).

### 15.4 Viseme track (`.vis`)
```json
{"durMs":2840,"v":[[0,"rest"],[120,"E"],[260,"U"],[400,"rest"]],"env":[0.0,0.12,0.55]}
```
- `v`: (ms, shape) pairs from the akshara rule ported from `chikuu-live.js`, stretched to the real MP3 length.
- `env`: loudness every 20 ms (0..1).
- Shapes: `rest A I U E O closed smile`.

### 15.5 `rig.json`
```json
{"id":"surya","size":[900,1200],
 "poses":{"idle":"surya_idle.webp","cheer":"surya_cheer.webp","think":"surya_think.webp"},
 "mouth":{"cx":452,"cy":610,"w":120,"h":70,"lip":"#7a2e1f","inside":"#5a1a14","tongue":"#d9706a"},
 "lids":[{"cx":395,"cy":470,"rx":34,"ry":22,"skin":"#e9b77c"},{"cx":510,"cy":470,"rx":34,"ry":22,"skin":"#e9b77c"}],
 "brows":[{"x1":360,"y1":420,"x2":425,"y2":415,"w":10,"color":"#5b3a1e"}],
 "ears":{"image":"surya_ears.webp","pivot":[450,330],"spring":{"k":60,"damp":8}},
 "pivotBody":[450,1150]}
```
Coordinates are in master-image pixels, edited by hand. Each pose image has the mouth area painted plain, at the same mouth position.

---

## 16. Puppet engine (`chikuu_core/puppet`)
- **Draw order:** ears → body pose image (200 ms crossfade) → lids → brows → mouth.
- **Mouth:** a vector shape with `open`, `wide` and `round` (0..1). It's drawn as two Bézier lips and a dark inside, with a tongue when `open > 0.4`.

  | Shape | open | wide | round |
  |---|---|---|---|
  | rest | 0.05 | 0.5 | 0.2 |
  | A | 0.9 | 0.6 | 0.2 |
  | I | 0.35 | 0.9 | 0 |
  | U | 0.35 | 0.2 | 1 |
  | E | 0.5 | 0.75 | 0.1 |
  | O | 0.7 | 0.35 | 0.8 |
  | closed | 0 | 0.5 | 0.3 |
  | smile | 0.15 | 0.85 | 0 |

  Values glide toward their target with a 60 ms critically damped spring. `open × (0.6 + 0.4 × env)`.
- **Lids:** blink every 2–6 s (random, from a seeded generator in tests), 140 ms long; half-closed for "sleepy".
- **Always alive:** breathing (y-scale 1 ± 0.012 at 0.25 Hz), bob (±4 px at 0.5 Hz), head tilt toward the speaker (±3°), squash on landing (y 0.94 / x 1.04 over 120 ms).
- **Ears:** one rotating layer on a spring (k 60, damp 8), kicked by bob and hops.
- **Budget:** under 8 ms per frame at 1080p on the demo TV. Images are decoded once; nothing is allocated per frame.
- Debug overlay (a key on the remote): dots at every anchor, plus the frame time.

---

## 17. TV app
- **Scenes:** `pairing`, `waiting`, `tv-room`, `card` (big picture + word in script, highlighted while spoken), `two-choice`, `summary` (friends hold a board with the learned-word pictures), `goodnight` (lights dim, friends wave, screen quiet).
- **Watchdog:** no packet for 5 s → `waiting` ("Surya is waiting for the phone…"). 2 min → `goodnight`, then a dim idle screen. A `hello` wakes it.
- **Remote:** arrows/OK in `two-choice` (sends `tap`). Back on the pairing view → "Reset pairing?".
- Foreground only; wakelock and Wi-Fi low-latency lock while connected.

---

## 18. Errors and fallbacks
| Failure | Detected by | Child sees | What happens |
|---|---|---|---|
| Provider unusable | `SpeechError` (6.2) | nothing different | switch provider; replay the PCM ring or "Say it once more" |
| All providers down | last error | two pictures | the session goes on by tap |
| Plan fallback slow | 2 s | (parent) category buttons | — |
| TV link lost | 3 missed beats | "Waiting for the TV…" on the phone | finish the turn, hold; after 2 min, summary on the phone |
| Pack missing | `packs.ready.missing` | cards-only scene | session runs |
| Audio file missing | `VoiceOut.prepare` error | caption only, friend mimes | logged; line skipped |
| Mic permission denied | permission API | parent sees how to allow it | child mode blocked |
| Bluetooth audio | route change | — | warning and recalibrate |
| Clock poor | all rtts high | — | best sample used; mouth may drift; debug flag |

---

## 19. Logging and privacy
- **Turn log** (phone only): per attempt, the times in the `attempt` table, plus provider, band, distance and every state transition. **No transcripts or audio.** Debug overlay (5 taps on the logo) shows the last 20 turns.
- **Cloud logs:** function, model, latency, tokens, error code. Never transcripts or nicknames.
- **Vendors:** until Sarvam's, Wispr's and Google's retention terms are checked and written down, only consented voices go through them. In the demo, the consenting parent is present.
- **Consent text** (plain):
  - **Stored on this phone:** the nickname, age band, word results and timings.
  - **Never stored:** audio, recordings, photos. No camera is used.
  - **Who hears speech while playing:** Sarvam, Wispr and Google (phone recogniser). They turn it into text and the app keeps none of it.
  - "Delete everything" is available at any time.

---

## 20. Tests and acceptance
| Level | What | Gate |
|---|---|---|
| Unit | `match` (7.5 + fixtures), phonetic key, transliteration tables, plan parser, turn logic (every row of 9), codec (every packet; version mismatch), mic gate (never listening during play; press-before-open ignored; < 300 ms ignored) | `flutter test` green |
| Unit | state machine: scripted fake-provider sessions hit **every row of 8.3**, plus stale `turnId` and stale-epoch timer cases, pause during playback, link loss during listening | every row hit (coverage list) |
| Build | collision check (all words), banned-feedback prefixes, every line has MP3 + `.vis`, manifest hashes | build fails on error |
| Voice regression | `wav_regression.py`: the consented WAV set through `sarvam`, `wispr` and `device`; accuracy per word | numbers in `test/results/` |
| Latency | 20 scripted turns on the demo phone + TV; turn log exported | median release → reaction ≤ 0.8 s (hold-to-talk) |
| Sync | phone voice vs TV mouth filmed at 240 fps ("pa-pa-pa") | mouth leads by 0–45 ms |
| Acceptance (brief) | (1) pairing by code; (2) "Today, fruits" → confirmed plan; (3) "enugu" and "elephant ante enugu" pass, silence → prompt at 5 s; (4) three misses → kind move-on and needs_practice; (5) mic never hears Chikuu; (6) runs on the demo Android phone + TV, and what fails elsewhere is noted | all pass twice in a row; README |

Golden frame-hash tests for the TV are deferred (they need a seeded clock and random source).

---

## 21. Config and secrets
- **App build config** (`--dart-define`): `SUPABASE_URL`, `SUPABASE_ANON_KEY` (public by design), default provider orders. **No vendor keys in any app.**
- **Supabase secrets:** `ANTHROPIC_API_KEY`, `SARVAM_API_KEY`, `WISPR_API_KEY`.
- **Studio `.env`** (laptop, never committed): `GEMINI_API_KEY`, `SARVAM_API_KEY`, `ANTHROPIC_API_KEY`.

---

## 22. Open items (verify before coding that part; task 0.7)
1. ~~Sarvam realtime~~: answered 28 Nov (see 6.3): `flush` exists with manual endpointing; `keyterms` hints exist; no client tokens, so `stt-proxy` stays.
2. **Supabase Edge Functions:** WebSocket relay support and the wall-clock limit on your plan; project in Mumbai.
3. **Wispr:** Telugu/Hindi, org approval, retention.
4. **`speech_to_text` on the demo phone:** Telugu pack, confidence, alternatives, early end.
5. **Demo phone:** start lag and out delay. **Demo TV:** frame time.
6. Native speakers for lines, aliases, blocklist and banned words.
7. Sibling names.
