# Chikuu: expert review log

## Review 1: architecture and build plan (28 Nov 2026)
An independent reviewer (Claude Opus, fresh context, briefed as a senior AI-systems and voice reviewer) read the overview, architecture v3 and build plan v3.

| # | Severity | Finding | Decision |
|---|---|---|---|
| 1 | Critical | ~45 tasks don't fit ~1.5 days | **Taken:** the build plan now has a must-have demo slice (Tier 1) and everything else as static screens (Tier 2). |
| 2 | Critical | The Gemini part-image pipeline will drift | **Taken:** one master image per character + vector mouths, lids and brows + 2–3 pose images (arch. v4 #8). |
| 3 | Critical | Child word recognition is a keyword check, not dictation | **Taken:** hints, early accept on partials, all alternatives, tests with child recordings (v4 #1, #2). |
| 4 | High | Audio on the phone makes lip-sync hard; suggests the TV play the voice | **Not taken. You chose "phone speaks".** Took the review's mitigations instead: pre-warmed players, real-start correction, mouth early not late, clap-test offset, late cue joins mid-line (v4 #7). Raised again as an open question. |
| 5 | High | Latency budget contradicts the 1.2 s silence rule | **Taken:** hold-to-talk main mode, honest budget, timings logged (v4 #4). |
| 6 | High | 40% edit distance gives false accepts/rejects | **Taken:** phonetic key + 40% rule + collision check (v4 #5). |
| 7 | High | Speech interface too thin | **Taken:** event stream + `VoiceOut` (v4 #3). |
| 8 | High | Link stack over-built | **Partly taken:** dropped HMAC and the cloud relay; **kept the 4-digit code** because the brief's acceptance test 1 needs it (v4 #6). |
| 9 | High | Sponsor could vanish from the demo | **Taken:** Wispr on the parent side, live on screen, provider badge (v4 #1). |
| 10 | Medium | Claude roles at runtime/build time | **Taken:** `judge` on Haiku, story tidy on Sonnet, the rest at build time (`07-AI-MODEL-PLAN.md`). |
| 11 | Medium | Own-story safety | **Taken:** blocklist + flag + code-checked tidy (v4 #10). |
| 12 | Medium | DPDP consent, vendor retention | **Taken:** only consented voices to vendors until terms are checked (risk 7). |
| 13 | Medium | Timers and miss rules contradict | **Taken:** three separate timers; "miss" and the level window defined in the low-level design. |
| 14 | Medium | Supabase Auth/RLS/sync not needed for the demo | **Taken:** local-only data for the demo (v4 #9). |
| 15 | Low | TV foreground, Wi-Fi power-save | **Taken:** in the low-level design. |
| 16 | Low | Voices for four characters | **Taken:** one voice pitch-shifted for the bunnies at build time. |

Also: "Did you say…?" for ages 3–5 → medium confidence counts as a match with a repeat-back (v4 #11). Ages 6–8 keep the brief's rule.

## Review 2: low-level design v1 → v2 (28 Nov 2026)
A fresh reviewer (Claude Opus, fresh context) read the LLD v1 with the architecture's section 0, the voice check and the Claude plan. Everything below was applied in LLD v2.

| # | Severity | Finding | Fix in v2 |
|---|---|---|---|
| 1 | Critical | Lip-sync start formula had the wrong sign (mouth ~200 ms early); calibration measured the wrong thing | `+ outDelay`; cue time includes a rolling median start lag; beep found by sample index; manual nudge slider (§4) |
| 2 | Critical | Mic could hear "Take your time"; a finger held from the last turn auto-started listening | Cancel the listen before any line; presses count only after the gate opens; < 300 ms ignored (§5) |
| 3 | Critical | Any speech error switched provider; late `Final` after early accept had no handler | Error table by kind; `turnId` on every event; timer epochs; early accept uses `cancel()` (§6.2, §8.2) |
| 4 | High | State machine holes: pause/TV-lost shared memory, resume deadlocks, time-limit loop, confirm/choice could stall | TV link is a flag; resume → wordPrompt; limit at turn boundaries = min(plan, daily); timeouts on confirm, choice and a 20 s auto-skip (§8) |
| 5 | High | One long WebSocket through Edge Functions isn't possible; region adds latency; Google gRPC hard to relay; audio lost on provider switch | One socket per turn, opened during the prompt; Mumbai region; JWT in header; Sarvam flush UNCONFIRMED with a silent-PCM fallback; Google cut; PCM ring replay (§6, §12) |
| 6 | High | Matching counter-examples ("amma idi" → mango; गाय; मछली; anusvara; c/k; "yenugu"; syllable echo) | Separator at joins; letter-only ai/au merge; medial-schwa keys; anusvara → n; c→k; initial ye; 1–3 token spans; alias-length rule; tie to target; age 3–5 guard; all-word collision check (§7) |
| 7 | High | Haiku thinking would eat max_tokens; per-request schemas; retries vs timeout; caching claim | Thinking disabled; one fixed schema; `maxRetries 0`, 1.8 s; caching claim removed (§13) |
| 8 | High | Story-tidy word check too strict; `tts-live` open to any text | Key + case-ending check; signed lines only; **tidy and tts-live moved to Tier 2** (§13.4) |
| 9 | Medium | Clock sync could reject every sample and never correct drift | Min-rtt in a sliding window, no cut-off, burst on every `welcome`, Wi-Fi low-latency lock (§4.1) |
| 10 | Medium | Acks/resends add nothing over TCP; ids repeat after reconnect | Acks removed; ids prefixed with a connection id; explicit `cueId` (§2) |
| 11 | Medium | Pairing gaps; QR needs the camera | Code overlay on `pair.required`; 30 s cooldown; multicast lock; QR removed (§3) |
| 12 | Medium | `judge` never wired; `otherWordId` unused; child repeats the word in confirm | `judge` → Tier 2; `otherWordId` removed; target match counts as yes (§9, §13) |
| 13 | Medium | Hold-to-talk start undefined; double 8 s timers; VAD floor | Button-down = start; one timer owner; floor capped at −50 dBFS (§6, §8.5) |
| 14 | Low | Rate-limit storage, missing table, scene enum, golden hashes, spoken numbers, banned-word inflections, delete-everything on TV | All fixed or deferred as noted (§2, §9, §11, §12, §14, §20) |

Decisions I made for you on review 2's questions (easy to change):
1. **TV drops mid-session:** finish the current turn, hold for up to 2 min, then give the summary on the phone.
2. **Story tidy and live TTS:** cut from the demo (Tier 2).
3. **Judge:** cut from the demo; rules only.
4. **Which limit wins:** the smaller of the plan's minutes and what's left of the daily limit, checked between words.
5. **Region:** Supabase project in Mumbai (`ap-south-1`).
6. **Short words for ages 3–5:** a near-match on a word shorter than 5 letters asks the child to try again (it doesn't auto-accept).
7. **Sarvam flush:** checked in task 0.7; if missing, release sends 1.1 s of silence.

