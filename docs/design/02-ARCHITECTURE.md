# Chikuu: architecture v4 (phone is the brain, TV is the stage)

*28 Nov 2026. Replaces v2. Decisions from you: Android phone app in **Flutter**; TV is **Android TV / Google TV**; characters built from your **Gemini** art by **AI tools + Claude** (no animator); cast = sibling pair (akka/anna + tammudu/chelli) plus the two bunnies, Surya and Vennela, with a language/look chosen by the parent. Points I could not confirm in current docs are marked **UNCONFIRMED**.*

*Update 28 Nov: product renamed **Chikuu**; added the features from the Chikuu brief: Telugu + Hindi with English mixed in, one speech interface with three adapters, the full "Repeat after me" rules, loose matching, parent sets the day by voice, an explicit state machine, time limit and pause, and the template summary (section 5a).*

## 0. v4 changes after the expert review (28 Nov)
An independent expert review (`09-REVIEW-LOG.md`) and a check of the voice models (`06-VOICE-MODEL-CHECK.md`) changed these decisions. **Where this section disagrees with a later section (sections 1–10 still describe v3 in places: QR, HMAC, cloud relay, `judge`, `tts-live`, Rig Studio, Wispr for the child), this section and `08-LOW-LEVEL-DESIGN.md` win.** The exact details are in `08-LOW-LEVEL-DESIGN.md`.

| # | Was | Now | Why |
|---|---|---|---|
| 1 | Wispr Flow is the child's main recogniser | **Sarvam `saaras:v4`** (WebSocket, `mode=codemix`) for the child. **Wispr Flow for the parent's voice** (plan for the day, grandparent notes), shown live on screen. Then Google `chirp_3`, then the phone's built-in recogniser, then tap. | Telugu and Hindi are documented for Sarvam, not for Wispr. Wispr is built for adult dictation, so the sponsor shines where it's strongest. |
| 2 | Open transcription | **Keyword check:** the expected word and its aliases go to the recogniser as hints; accept as soon as any partial result matches; check every alternative. | Small children's speech is hard for every recogniser. |
| 3 | `listen() → {text, confidence}` | **Event stream:** `speechStart`, `level`, `partial(alts)`, `final(alts, conf?)`, `error(kind)`, plus `cancel()`. Speaking is a separate `VoiceOut`. | Partials, cancelling and typed errors are needed. |
| 4 | Hands-free listening with a 1.2 s silence end | **Hold-to-talk is the main mode** (releasing ends the turn exactly); hands-free with 1.2 s silence stays as an option. Separate timers: *start* (5 s prompt, 10 s skip), *silence end* (1.2 s), *max length* (8 s). | Children pause mid-word; the old latency claim didn't add up. Every turn's timings are logged. |
| 5 | 40% edit distance on plain roman text | **Phonetic key first** (drop vowel length and aspiration, merge retroflex/dental, v=w, ph=f, drop the final "a"), then the 40% rule (0 edits for words of 3 letters or fewer); any-word matching only for answers of 4 words or fewer; a build-time check that no two words in a session collide. | Fewer false accepts *and* false rejects. |
| 6 | NSD + 4-digit code + 128-bit key + HMAC + cloud relay | **NSD discovery with a typed IP:port fallback + 4-digit code → a session token.** No HMAC challenge, **no cloud relay** (the pocket router is the fallback). | Each piece was half a day of work with its own failure modes. |
| 7 | Phone voice and TV mouth meet at a clock time | Phone voice stays (your decision). Added: a pre-warmed player per line; the phone reports the **real start time** from the player's position, and the TV corrects the mouth; the mouth may start up to 40 ms **early, never late**; a per-phone offset set by a one-time "clap test"; a late cue joins mid-line and is never dropped. | Android audio start delay varies by 30–200 ms. People notice voice-before-mouth at about 45 ms and tolerate voice-after-mouth up to about 125 ms. |
| 8 | 8 Gemini mouth images, eyes, brows, 6 arm images per character | **One master image per character with the mouth painted out.** Mouths, eyelids and brows are **drawn as vector shapes** in code. 2–3 full-body pose images crossfade. Life comes from whole-body bob, breathing, tilt and squash, plus spring ears. Pivots are written by hand in JSON (no Rig Studio). | Gemini edits drift in style. The vector approach is reliable and quick. |
| 9 | Supabase Auth + Postgres + RLS + Drift sync | **Demo: everything stays on the phone** (family, consent, progress in SQLite). Supabase is only the key vault and AI proxy (Edge Functions). Cloud accounts come after the hackathon. | Matches the brief ("no database for the prototype"). |
| 10 | Own story read back as is | **Safety check first:** a word blocklist plus a `flag` from Claude. A flagged story is not read back or drawn; the parent sees a calm note. The tidy may only reuse the child's words plus a small list of joining words, **checked in code**. | A child may say something unsafe or disclose harm. |
| 11 | "Did you say…?" for everyone | Kept for ages 6–8 as the brief says. For **ages 3–5**, medium confidence counts as a match, and the friend says the word back. (Little children say "yes" to everything.) | Child development. |
| 12 | All four friends must be live | **Demo floor: one sibling + one bunny live**, the other two if time allows (same engine, so it's only art). | Time. |
| 13 | Two languages fully | **Telugu polished first, then Hindi for the same 5 words** (content only, no code change). | Time. |
| 14 | `judge`, story tidy and live TTS at runtime | **Tier 2** (after the demo). The demo's only live Claude call is the parent-plan fallback. QR pairing and the cloud relay are removed. | Review 2: repeat-after-me is decided by rules; fewer moving parts. |

---

## 1. The big idea in one picture

```
            ┌──────────────────────── HOME WI-FI (same network) ────────────────────────┐
            │                                                                           │
  ┌─────────▼──────────┐   small instruction packets (WebSocket, < 2 KB/s)   ┌──────────▼──────────┐
  │  PHONE = the BRAIN │ ──────────────────────────────────────────────────▶ │  TV = the STAGE     │
  │  Chikuu Phone app │ ◀────────────────── acks, status, "ready" ───────── │  Chikuu TV app     │
  │  (Flutter, Android)│                                                      │  (Flutter, Google TV)│
  │                    │                                                      │                     │
  │ • mic AND speaker  │                                                      │ • draws the characters│
  │ • session director │                                                      │   at 60 fps          │
  │ • turn + level     │                                                      │ • makes NO sound:    │
  │   engines          │                                                      │   the phone speaks   │
  │ • parent screens   │                                                      │ • lip-sync, poses,   │
  │ • decides EVERYTHING│                                                     │   pictures, captions │
  └─────────┬──────────┘                                                      └──────────┬──────────┘
            │ HTTPS (tokens, AI judge, sync)                    content packs (download once) │
            ▼                                                                                 ▼
  ┌──────────────────────────────────────── CLOUD ────────────────────────────────────────────────┐
  │ Supabase: parent accounts, family settings, progress (RLS), content packs on Storage/CDN,      │
  │           Edge Functions = key vault + proxies                                                 │
  │ Wispr Flow (speech → text)   Claude claude-haiku-5-5 (open answers, story tidy)                │
  │ Sarvam bulbul:v4-flash (Telugu voice, build time + story read-back)   saaras:v4 (STT fallback) │
  └────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**Why the phone sends instructions, not video.** Mirroring or streaming video from phone to TV would mean 5–10 Mbit/s of video, 150–300 ms delay, blurry compressed characters, a hot phone, and a phone screen that can't also be the microphone. Instead the phone works like a game server: it sends *"Surya says line te.word.042 with the happy pose, starting at 18:30:05.120"*. The TV already holds the art and draws it perfectly at 60 frames a second; the phone plays the voice at the same moment. Each packet is a few hundred bytes.

**Why phone-led.** The phone is the device the parent owns, signs into and carries. It has the microphone and a good processor. It's also the only device that ever handles the child's voice or any personal data. The TV is a "dumb but beautiful" screen that knows nothing about the child except the nickname used in a greeting.

---

## 2. Components

### 2.1 Chikuu Phone (Flutter, Android)
| Module | Job |
|---|---|
| **Parent mode** | Sign-in, consent, *Choose your friends* (language, cast, look), schedule, controls, approvals, progress. |
| **Child-mic mode** | One big button (or hands-free), 3-second hold + PIN to leave. Shows a small copy of the active friend so the child knows they're being heard. |
| **Habit moments** | Morning brushing song etc., played *on the phone itself* using the same puppet engine as the TV (no TV needed). |
| **Session director** | The state machine for a TV session: greet → activities in today's order → wind-down handover (Surya yawns → Vennela) → goodnight. Owns the timer. Decides who speaks each line. |
| **Turn engine** | Matches what the child said to what we expected. Telugu normaliser, transliteration, edit distance. Uses rules first and calls Claude only for open answers. |
| **Level engine** | Blocks, unlocks, the 80% rule, "hard words", today's focus. |
| **Voice in** | Mic (16 kHz mono PCM) → silence detector → Wispr Flow streaming; Sarvam fallback; sends the child's loudness to the TV 15 times a second so the friends nod along. |
| **TV link** | Finds the TV, pairs, keeps a WebSocket open, syncs clocks, sends cues, handles reconnects. |
| **Local store** | SQLite (Drift). Works offline and syncs progress to Supabase when online. |

### 2.2 Chikuu TV (Flutter, Android TV / Google TV)
| Module | Job |
|---|---|
| **Stage** | Scenes (TV-world room, story pages, picture cards), the **puppet engine** for every character, Telugu captions with karaoke highlight. |
| **Lip-sync** | The TV makes **no sound**. It drives mouth shapes from the line's viseme track, starting at the cue's time, so the mouth moves while the phone plays the voice. |
| **Link server** | WebSocket server on the TV, advertised on the Wi-Fi as `_chikuu._tcp`; shows the 4-digit pairing code. |
| **Pack cache** | Downloads content packs (art, viseme tracks, pictures, stories; no audio) directly from the CDN. They don't pass through the phone. |
| **Watchdog** | If the phone goes silent for 5 s: "Surya is waiting for the phone…" (calm). After 2 minutes: the goodnight scene, then the screen goes quiet. |

### 2.3 Shared Dart package: `chikuu_core`
The message protocol, the **puppet engine**, content models and the Telugu text utilities. Both apps use it, so the phone's habit moments and the TV render the same characters identically.

### 2.4 Cloud
| Service | Job |
|---|---|
| **Supabase Auth** | Parent sign-in by email code. Children never sign in. |
| **Supabase Postgres + RLS** | Family, settings, cast, progress, approvals; every row is filtered by family. |
| **Supabase Storage** | Content packs, served by CDN; relatives' recorded stories (private bucket). |
| **Edge Functions** | `voice-token` (mints a Wispr client token per session), `judge` (Claude proxy), `tts-live` (Sarvam proxy for story read-back), `invite` (relative upload link). **No API key ever lives on a phone or TV.** |
| **Content Studio** (runs on a laptop) | Turns approved scripts and art into versioned content packs (Section 4). |

---

## 3. Phone → TV link: discovery, pairing and packets

### 3.1 Finding the TV
1. The TV app starts a WebSocket server on a free port and advertises it on the Wi-Fi as service `_chikuu._tcp` (Android NSD; Flutter `nsd` package, which supports both registering and discovering).
2. The phone app browses for `_chikuu._tcp` and lists "Living room TV".
3. **Fallbacks** (some routers block discovery): the TV shows a QR code holding its IP and port, which the phone scans. If phone and TV can't reach each other on the LAN at all (guest networks, "AP isolation"), both connect to a **cloud relay** (a Supabase Realtime private channel) with the same packets. That's slower (~100–200 ms) but works anywhere.

### 3.2 Pairing (once per TV)
1. The TV shows a 4-digit code, valid for 10 minutes; 5 wrong tries make a new one.
2. The phone sends the code. The TV answers with a random 128-bit **pairing key**, stored in secure storage on both.
3. On every later connection, the TV sends a random challenge and the phone answers with an HMAC made from the pairing key. **Only paired phones can drive the TV.** The parent can unpair from Controls.

### 3.3 Clock sync (so the phone's voice and the TV's mouth start together)
The phone sends `clock {t1}` and the TV replies with its time. The phone works out the offset and round-trip time, repeating every 10 s and keeping the best of the last five. Cues carry a **TV-clock start time** about 150 ms in the future, The phone starts the audio at that moment on its own clock, and the TV starts the mouth and pose at the same moment on its clock, so they line up within a frame. Bluetooth speakers add delay, so the demo uses the phone's own speaker (or a wired one).

### 3.4 Packets (JSON over WebSocket; MessagePack later if needed)
| Packet | Direction | Example / purpose | Size |
|---|---|---|---|
| `hello` / `auth` | both | protocol version, HMAC challenge/answer | ~200 B |
| `packs.need` / `packs.ready` | phone→TV / TV→phone | "make sure pack `te-core@14` is cached" | ~150 B |
| `scene` | phone→TV | `{scene:"tv-room", cast:["akka","tammudu","surya","vennela"], look:"te-everyday"}` | ~200 B |
| `cue` | phone→TV | `{id, at, actor:"surya", line:"te.word.042", pose:"point", face:"happy", look:"card", caption:true}` | ~300 B |
| `card` | phone→TV | show/hide a picture (`banana`), story page | ~120 B |
| `listen` | phone→TV | start/stop: friends lean in, ear-cup pose | ~80 B |
| `level` | phone→TV | `{v:0.62}` child loudness, 15/s while listening | ~40 B each |
| `react` | phone→TV | `{actor:"vennela", kind:"giggle"}` | ~80 B |
| `snapshot` | phone→TV | full state after a reconnect | ~2 KB |
| `goodnight` / `end` | phone→TV | end the session | ~80 B |
| `ack`, `beat` | TV→phone | acks by `id`; heartbeat every second | ~40 B |

**Total while talking: under 2 KB/s. LAN delay is usually under 20 ms.** Every packet has a `seq`. The TV runs cues in order and drops stale ones.

**What never goes to the TV:** the child's audio, transcripts, progress, anything about the parent. The TV gets only the nickname for greetings, sent each session and never stored.

---

## 4. Bringing the characters alive (art → moving, talking friends)

No animator, so we build a **cut-out puppet** system: the same idea as the live anime rig you liked, but with your Gemini artwork as the parts. It's the technique behind most 2D VTuber avatars: layered images, pivots, swaps and procedural motion.

### 4.1 Art pipeline (Content Studio, on a laptop)
1. **Lock each character (Gemini image model, "Nano Banana" family).** One **master sheet** per character: front-facing, neutral, arms slightly away from the body, flat plain background, high resolution. That's four masters for the demo: akka, tammudu, Surya bunny, Vennela bunny. Every later image uses the master as a **reference image**. Google says the model supports multiple reference images and character consistency, but also that it "may not always get it right", so every part is checked by eye.
2. **Generate the parts by editing the master** (same pose, same framing):
   - eyes open / half / closed
   - **8 mouth shapes**: rest, అ/ఆ open, ఇ/ఈ wide, ఉ/ఊ round, ఎ/ఏ half, ఒ/ఓ oval, ప/మ closed lips, big smile
   - brows for happy, thinking, surprised and sleepy
   - arm poses: down, wave, point, hand-to-chin, cheer, hug-bunny
   - bunnies: ears up / flopped
3. **Cut out** each image with a local background remover (`rembg`), so no child-related images leave the laptop.
4. **Align and slice.** A Studio script lines every variant up with the master (OpenCV feature matching), then cuts it into parts (head, hair, eyes, mouth, brows, torso, arms, ears, tail) with transparent PNGs and bounding boxes.
5. **Rig file (`rig.json`).** For each part: pivot point, parent (body → head → ears), draw order, and **swap sets** (mouth ×8, eyes ×3, brows ×4, arms ×6). Made in a small local **Rig Studio** web page (drag pivots, test poses).
6. **Variants (languages, outfits, skin tones)** are **swap sets on the same rig**: an outfit is just another torso/arm/leg layer set generated from the same master pose. For the Sunday 29 Nov submission, only the Telugu everyday look is built; the others are "Coming soon".

### 4.2 Puppet engine (in `chikuu_core`, Flutter `CustomPainter`)
- **Layers:** draws the rig's parts with transforms (and `drawVertices` mesh warps for squash-and-stretch on bodies and ears).
- **Always-alive layer:** breathing, blinking, eye darts, idle fidgets, **spring physics** on bunny ears, braids and the kanduva. This is what makes them feel alive and not like a slideshow.
- **Poses and states:** idle, talk, listen, think, cheer, wave, point, hug, sleepy, *hop in from the TV edge*, *wave goodbye and walk home*. They blend smoothly, as in the prototype.
- **Lip-sync:** each pre-made line ships with a **viseme track** built from its Telugu syllables (the rule already proven in `chikuu-live.js`), stretched to the MP3's real length. During playback, audio loudness scales how wide the mouth opens.
- **Look-at:** heads and eyes turn toward whoever is speaking, the picture card, or "the child" (the camera).
- **Who speaks:** the director gives each line to a role. **Default:** the sibling who matches the activity speaks (akka for stories, tammudu for games). The bunnies react: Surya hops and cheers, Vennela giggles and claps, with an occasional short line. A **bunnies-only** cast is supported by giving the bunnies the speaking roles.

### 4.3 Special moments as pre-made video (optional)
"Knock from inside the TV", the hop-in, and the goodnight walk home can also be short pre-rendered clips (image-to-video from the same Gemini art), played on the TV between live segments. **UNCONFIRMED:** which Google video model or app you have access to, and its licence. The demo works without these.

### 4.4 Why not 3D or Rive for the demo?
- **3D** (Blender/VRM) needs modelling and rigging skills and a fast TV GPU.
- **Rive** gives lovely results, but someone has to rig by hand in its editor.
- The **cut-out puppet** reuses your existing art, is fully code-driven (Claude can build and tune it), runs on cheap TV hardware, and is the same technique the live prototype already proved. If a designer joins later, a Rive rig can replace a puppet without changing the protocol.

---

## 5. Voice pipeline (all on the phone)

```
child speaks ─▶ phone mic (16 kHz PCM) ─▶ silence detector ──┬─▶ level 15/s ─▶ TV (friends nod)
                                                              └─▶ Wispr Flow WebSocket (client token,
                                                                   language ["te"], dictionary_context =
                                                                   expected words) ─▶ transcript
transcript ─▶ TURN ENGINE (phone, rules, <10 ms) ──▶ match? ─▶ director picks reply line ─▶ cue ─▶ TV
                         └─ open answer? ─▶ Edge fn `judge` ─▶ Claude claude-haiku-5-5 (JSON verdict,
                                            chooses only from pre-written reply ids) ─▶ cue ─▶ TV
```
**Latency budget (child stops talking → friend reacts), v4:** with hold-to-talk, end of speech is the release (0 ms); final transcript 300–500 ms (often faster, because a matching *partial* is accepted early); rules under 10 ms; cue to TV ~20 ms; audio start 50–200 ms. That's **about 0.4–0.8 s** with hold-to-talk and **about 1.6–2 s** hands-free (1.2 s silence wait), plus ~1 s when Claude is needed. Every turn logs its timings, so these numbers get measured on the demo phone.

**Own story:** the phone records up to 60 s and streams it to Wispr. Claude tidies the transcript into 3–5 lines in Telugu script, keeping the child's words and adding no events. Pictures are picked from our library by tag. Sarvam `bulbul:v4-flash` reads it back through `tts-live`; the phone plays it while the TV moves Vennela's mouth from the syllables.

**Fallbacks:** if Wispr's Telugu is weak (**UNCONFIRMED until the day-1 test**), switch to Sarvam `saaras:v4` with one setting. If both fail, the phone shows big picture buttons to tap, and no child ever gets stuck.

---

## 5a. Speaking, listening and the session (from the Chikuu brief)

### Languages
- Telugu and Hindi first; English words are accepted inside either. The parent picks the child's language, and recognition listens in that language.
- All text lives in language files (`content/<lang>/words.json`, `lines.json`, `ui.json`). Adding Tamil, Kannada or Bengali needs no code change.
- Parent screens: English plus the family's language.

### One speech interface (`SpeechProvider` in `chikuu_core`)
`listen(lang) → {text, confidence}` and `speak(lineId, lang)`. Three adapters, chosen by a setting:
1. **`wispr`**: Wispr Flow streaming. Main choice if Telugu/Hindi pass test 0.1 and our org is approved.
2. **`sarvam`**: `saaras:v4` for listening, `bulbul:v4-flash` for speaking. Check the current docs when writing it; never guess an endpoint.
3. **`device`**: the phone's built-in Android recogniser (`speech_to_text` package) and device voice (`flutter_tts`), `te-IN` / `hi-IN` / `en-IN`. Needs no keys, so the app **always runs**. Telugu quality on the demo phone is UNCONFIRMED (test 0.6).

Pre-recorded audio (`audio/<lang>/<lineId>.mp3`, made at build time) always wins over live speech when it exists.

**Who speaks:** the **phone** plays every voice; **the TV makes no sound** (decided 28 Nov). The TV still moves the speaking friend's mouth in time, using the cue's start time and viseme track. The mic and the speaker are on the same phone, so the rule is simple: the mic is **closed while the phone is speaking and for 500 ms after**, and Chikuu never hears itself.

### "Repeat after me": turn rules
| Moment | What happens |
|---|---|
| Prompt | A friend says the word twice, slowly, then "Now you say it" (ఇప్పుడు నువ్వు చెప్పు / अब तुम बोलो). The TV shows a big picture with the word in script. |
| Listening | The turn ends after **1.2 s of silence** or **8 s total**. |
| Silence | At **5 s**: "Take your time." At **10 s**: offer to skip. |
| High confidence | Accept: picture pops, friends cheer. |
| Medium | "Did you say *enugu*?" with the picture; the child says "yes" or taps. |
| Low | "I couldn't hear you, say it again" (once), then two pictures to tap. |
| Close but not right | Never "wrong". The friend says the word again: "Try again, I'm here." |
| Three tries used | "That was a good try, let's do another", and move on. |
| Missed twice | The word is saved as `needs_practice`. |
| Level | Three right in a row → up; two misses → down. The demo only records the level. |

**Confidence** = the recogniser's score combined with how close the match is. Android often returns no score, so when the score is missing, closeness decides.

### Matching (`match.dart`, unit-tested)
- Normalise case and whitespace; strip punctuation.
- Accept any alias of the word in **any** language listed for it.
- Split into words and accept if **any** word matches, so "elephant ante enugu" passes.
- Near-sounds pass: edit distance up to about **40% of the word's length**.
- Compare in **script and in roman**. Recognisers return script ("ఏనుగు", "हाथी"), and English said inside Telugu comes back in Telugu letters ("ఎలిఫెంట్"). So we transliterate script to roman before comparing, and the aliases also list script spellings.

### Word file (`content/words.json`)
```json
{"id":"elephant","image":"elephant.png","category":["animals"],
 "te":{"script":"ఏనుగు","roman":"enugu","aliases":["enugu","enugulu","ఏనుగు","ఎలిఫెంట్"]},
 "hi":{"script":"हाथी","roman":"haathi","aliases":["hathi","haathi","हाथी"]},
 "en":{"roman":"elephant","aliases":["elephant"]}}
```
- First 10 words: elephant, cat, dog, mango, banana, cow, bird, fish, apple, sun.
- Each category needs at least 5 words, so "fruits" adds grapes and guava.
- A native speaker checks every Telugu and Hindi entry before the demo.

### Parent sets the day by voice
1. The parent says "Today, fruits" (ఈరోజు పండ్లు / आज फल).
2. The phone matches category names from the language files, with plain rules and no AI.
3. It shows "Today: fruits: mango, banana, apple, grapes, guava. Okay?"
4. The parent taps or says "yes".

### Session state machine (`session_machine.dart`, one file)
```
idle → setup → greeting → word_prompt → listening → evaluating → feedback ─┬→ word_prompt (next word / retry)
                                                                           └→ summary → goodnight → idle
any state → paused (pause button) → back where it was
any state → time_up (daily limit reached) → summary
```
- Every transition lives in one table, and each one is logged.
- A text-only fake `SpeechProvider` drives the machine in tests.
- The session director (2.1) runs on top of this machine.

### Summary
- Made from a fixed template, never free text: words learned, words that need practice, tries, and level. It states only what the child said and did.
- The parent sees it written on the phone and hears it spoken.
- It can be exported as JSON.

---

## 6. Data (Supabase Postgres, RLS by family)
Unchanged from v1 (family, parent, child, tv_device, session, attempt, word_progress, block_progress, child_story, relative_story, consent_log), plus:
```
family_cast   family_id, language ('te'), cast jsonb   -- e.g. {"host":["akka","tammudu"],
              -- "buddies":["surya","vennela"], "mode":"siblings+bunnies"}
              look jsonb   -- {"outfit":"everyday","skin":"s3","accessories":{"bindi":false}}
tv_device     + pairing_key_hash, last_ip (no other TV data)
```
These are choices about the *characters*, not facts about the child, so the "store as little as possible" rule holds. The phone keeps a local copy (Drift/SQLite) and syncs.

**Content packs** (Storage, versioned, with a manifest of SHA-256 hashes): `te-core@N` / `hi-core@N` (lines, MP3s, viseme tracks, words, blocks; the phone keeps the MP3s, and the TV skips them), `story-chinnu-toys@N`, `cast-te-everyday@N` (rigs and parts for the four characters). The phone and TV cache them and re-download only what changed.

---

## 7. Tech stack (check versions when each package is added)
| Area | Choice |
|---|---|
| Apps | Flutter (stable), Dart; one repo with `apps/phone`, `apps/tv`, `packages/chikuu_core` |
| Phone mic | `record` (PCM stream) |
| Audio playback | `just_audio` |
| Discovery | `nsd` (register on TV, discover on phone) |
| TV server | `dart:io` `HttpServer` + `WebSocketTransformer` |
| Phone client | `web_socket_channel` |
| Local DB | `drift` (SQLite) |
| Cloud | `supabase_flutter`; Supabase Edge Functions (TypeScript) |
| Secure storage | `flutter_secure_storage` (pairing key, tokens) |
| Keep awake | `wakelock_plus` on TV and on the phone in child-mic mode |
| Content Studio | Python: Gemini API (image edits), `rembg`, OpenCV, Sarvam TTS, pack builder; a small Rig Studio web page |
| AI | Wispr Flow API (STT), Claude `claude-haiku-5-5` (judge, tidy), Sarvam `bulbul:v4-flash` (TTS) and `saaras:v4` (fallback STT) |

The existing HTML screens in `03-screens.html` stay as the **visual spec** for the Flutter screens.

---

## 8. Privacy and safety
- Child audio goes only from phone → speech service and is never stored. The TV never receives it.
- No camera, no emotion detection, no scoring of behaviour, no open chat, no ads; reports say what the child *did*.
- A consent screen before any child use says plainly what is stored. Daily time limit and pause button on the parent side.
- Pre-written, approved lines only. Claude can choose among reply ids and tidy the child's own story; it never writes story content.
- Consent at setup; "Delete everything" wipes cloud rows, packs specific to the family, and the phone's local DB, and unpairs the TV.
- LAN packets are authenticated by the pairing key. The cloud relay uses private channels.

---

## 9. Demo-day setup (submission Sunday 29 Nov, night)
- **Bring your own pocket Wi-Fi router.** Venue Wi-Fi often blocks devices from seeing each other. Phone and Google TV both join your router.
- Content packs pre-loaded on the TV, so the demo doesn't depend on venue internet except for speech and Claude.
- Backup: the cloud-relay mode (phone hotspot) and the tap-to-answer buttons.
- Install the TV app by sideloading (developer mode + `adb install`). A Play Store listing is not needed for the demo.

## 10. Open risks
1. **Child speech accuracy for every recogniser** (no vendor publishes child figures). Test with consented recordings of real children, not only adults. Wispr's Telugu/Hindi support is not documented.
2. **Gemini part consistency** (mouths and eyes must line up with the master). Mitigation: the alignment script, and if a part drifts, regenerate it or redraw it as a simple vector shape.
3. **Flutter on Android TV:** D-pad focus and performance on low-end sticks. Test on the real TV on day 1.
4. **Wispr data retention for children's audio** and the **Gemini image licence:** confirm before any public launch.
5. **Android's built-in recogniser in Telugu** (the `device` adapter): quality and whether it gives a confidence score are UNCONFIRMED (test 0.6).
6. **Recognisers return script, not roman:** matching must transliterate, or "enugu" will fail.

7. **Vendor data terms** (Wispr, Sarvam, Google): retention and training on children's audio unknown. Until checked, only consented voices go to vendors.
8. **Phone audio start delay** on the demo phone: measure with the clap test.

## Sources (checked 28 Nov 2026)
- Voice model check: `06-VOICE-MODEL-CHECK.md`
- Gemini image models: [Gemini 2.5 Flash Image announcement](https://developers.googleblog.com/en/introducing-gemini-2-5-flash-image/), [Nano Banana Pro](https://deepmind.google/models/gemini-image/pro/), [consistent imagery codelab](https://codelabs.developers.google.com/gemini-consistent-imagery-notebook), [Vertex AI blog](https://cloud.google.com/blog/products/ai-machine-learning/gemini-2-5-flash-image-on-vertex-ai/)
- Cast (future plain-Chromecast support): [Custom Web Receiver](https://developers.google.com/cast/docs/caf_receiver/basic), [Web Receiver migration (custom messages)](https://developers.google.com/cast/docs/migrate_v2/receiver)
- Local discovery: [Android NSD guide](https://developer.android.com/training/connect-devices-wirelessly/nsd), [`nsd` package](https://pub.dev/documentation/nsd/latest/)
- Wispr Flow: [WebSocket API](https://api-docs.wisprflow.ai/websocket_api), [introduction](https://api-docs.wisprflow.ai/introduction)
- Sarvam: [Bulbul](https://docs.sarvam.ai/api-reference-docs/getting-started/models/bulbul.md), [Saaras](https://docs.sarvam.ai/api/api-guides-tutorials/models/saaras)
- Supabase: [Realtime authorization](https://supabase.com/docs/guides/realtime/authorization)
