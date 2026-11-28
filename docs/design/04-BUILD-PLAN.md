# Chikuu: build plan v4 (Sat 28 → submit Sun 29 Nov, night)

Goes with `02-ARCHITECTURE.md` v4 and `08-LOW-LEVEL-DESIGN.md` (LLD). Every task names the LLD section it builds and has a "done when" check.
**Opus** = protocol, sync, voice pipeline, matching, state machine, puppet core, reviews. **Sonnet** = screens, content, scripts, tests. **Haiku** = running suites and checks.
⚑ = critical path. **Deadline: Sunday 29 Nov 2026, night (IST).** Working target: **feature freeze 18:00, demo video and submission done by 22:00**, leaving two hours of slack.

## Schedule (IST)
| When | Goal | Tasks | Checkpoint (if missed, apply the next cut) |
|---|---|---|---|
| **Sat 28, now → 19:00** | Risks answered | Block 0 (0.1–0.7), 1.1 | Sarvam hears Telugu on the phone; TV runs Flutter < 8 ms/frame; ping works |
| **Sat 28, 19:00 → 24:00** | Skeleton end to end with the fake voice | 1.2, 1.3, 4.2, 4.3, 3.1, 5.1 | Text-only session runs pairing → 5 words → summary, with the TV showing cards |
| **Sun 29, 08:00 → 13:00** | Real voice + live friends | 4.1, 1.4, 1.5, 2.1–2.4, 3.2, 5.3 | Child says "enugu" → friend on TV reacts with lip-sync |
| **Sun 29, 13:00 → 18:00** | Parent plan, summary, Hindi, polish | 4.4, 4.5, 5.2, 5.4, 5.5, 3.3, 3.4 | Full slice runs twice in a row. **Feature freeze 18:00** |
| **Sun 29, 18:00 → 22:00** | Prove and submit | 6.1, 6.2, 6.3, 6.4, 6.5 | Acceptance tests pass; demo video recorded; README; submitted |

**Cuts, in order, at any missed checkpoint:** (1) Hindi becomes one word only. (2) Second live friend becomes a still picture that bounces. (3) `wispr` adapter → plan by Sarvam (keep the Wispr badge only if it really runs). (4) Reconnect/snapshot. (5) Automatic calibration → manual slider only. (6) Puppet ears/squash → breathing and mouth only. **Never cut:** pairing by code, one live friend with lip-sync, voice → reaction, kind retry, summary, goodnight.

## The demo slice (Tier 1: must work, rehearsed 20 times)
Consent → parent says "Today, fruits" **with Wispr Flow live on screen** → pair TV by 4-digit code → one sibling + one bunny hop in → repeat after me, 5 words in Telugu (hold-to-talk) → kind retry and "good try" → summary spoken and written → goodnight. Then the same 5 words in Hindi.

**Tier 2 (static screens only, shown as "next"):** odd one out, value story, my own story, habit moment, more cast and looks, progress map, cloud accounts, relative stories.
**Winning moment:** the child says "elephant ante enugu", and in under a second the bunny gasps "ఏనుగు!" and the elephant card pops. Then the child says it wrong on purpose, and Surya kindly says it again.

---

## Block D: low-level design (done 28 Nov, reviewed twice)
| # | Task | Model | Done when |
|---|---|---|---|
| D.1 | Expert review of architecture v3 → v4 decisions (`09-REVIEW-LOG.md`) | Opus | ✓ done |
| D.2 | Voice model check for Telugu/Hindi/translation (`06-VOICE-MODEL-CHECK.md`) | Sonnet | ✓ done |
| D.3 | Claude model plan (`07-AI-MODEL-PLAN.md`) | Opus | ✓ done |
| D.4 | Low-level design (`08-LOW-LEVEL-DESIGN.md`) | Opus | ✓ written |
| D.5 | Expert review of the low-level design; fixes applied (LLD v2) | Opus | ✓ done (`09-REVIEW-LOG.md`, review 2) |

## Block 0: risks first (first ~3 h)
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 0.1 ⚑ | **Voice regression set:** record 10 words × (2 adults + 2 consented children) in Telugu and Hindi as WAV; script `wav_regression.py` | §20 | Sonnet | Files exist; script runs |
| 0.2 ⚑ | Run 0.1 through **Sarvam** `saaras:v4` codemix, **Wispr** (if approved), and the **phone's built-in** recogniser | §6.3 | Opus | Accuracy per word and provider in `test/results/`; provider order decided |
| 0.3 ⚑ | **Flutter on the TV:** hello world sideloaded; a 1080p test with 2 big images + bob + vector mouth | §16 | Sonnet | Frame time < 8 ms measured |
| 0.4 ⚑ | **Phone ↔ TV spike:** NSD + `/ws` + ping | §3 | Opus | Ping < 30 ms on the pocket router |
| 0.5 | **Audio start delay** on the demo phone (calibration beep) | §4.4 | Opus | Median delay noted |
| 0.6 | Keys: Sarvam, Anthropic, Supabase (+ Wispr approval, Gemini for art) | §21 | you | Each works from a test call; stored in Supabase secrets |
| 0.7 ⚑ | Check the open vendor items: Sarvam flush message, client tokens, hints; Supabase WebSocket relay + time limit; create the project in Mumbai | §22 | Sonnet | Answers written into LLD §22 |

## Block 1: foundations
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 1.1 | Repo layout, lints, both APKs build | §1 | Sonnet | `flutter build apk` passes for phone and TV |
| 1.2 ⚑ | Protocol codec + all packet types + ack/resend + beat | §2 | Opus | Every packet round-trips; version mismatch rejected |
| 1.3 ⚑ | Content: `words.json` (fruits + animals, 5+ each), `categories.json`, `lines.json` te/hi, `ui.json`, banned-feedback, blocklist, connectives | §15 | Sonnet | Schema-valid; native speaker checked |
| 1.4 ⚑ | Studio: TTS build (Sarvam), `.vis` tracks with loudness, keys + collision check, manifest | §15 | Sonnet | Every line has MP3 + `.vis`; collision check passes |
| 1.5 | Backend: auth, rate limit, `stt-proxy` (one socket per turn), `plan` (Claude Haiku), `voice-token` stub, dev TTS/STT routes, shell tools | §12–13 | Opus | ✓ **Built 28 Nov** as a local Node server in `chikuu/server` (25 tests pass with fake Sarvam/Claude). Still to do: `check.cmd` green with your real keys; move to Supabase Edge Functions after the demo slice works. |

## Block 2: friends come alive (needs your 2–4 master images)
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 2.1 ⚑ | Master images in Gemini: one per character, mouth area plain, plus 2 extra poses each | §15.5 | you (prompts from Claude) | Approved |
| 2.2 ⚑ | `rig.json` by hand (mouth, lids, brows, ears, pivots) + debug overlay | §15.5 | Sonnet | Overlay dots sit on the right spots |
| 2.3 ⚑ | Puppet engine: pose crossfade, vector mouth table, lids, breathing, bob, tilt, squash, spring ears | §16 | Opus | Idle looks alive at < 8 ms/frame on the TV |
| 2.4 ⚑ | Lip-sync: viseme track + loudness envelope, mouth lead 40 ms | §4.3, §15.4 | Opus | Filmed at 240 fps: mouth leads by 0–45 ms |

## Block 3: link and stage
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 3.1 ⚑ | Pairing: code, QR, token, forget/reset | §3 | Opus | Fresh TV pairs in < 30 s; wrong code refused |
| 3.2 ⚑ | Clock sync + cue scheduler + `cue.started` correction + calibration | §4 | Opus | Sync test in 2.4 passes |
| 3.3 | TV scenes: waiting, tv-room, card, two-choice, summary, goodnight; watchdog | §17 | Sonnet | Golden cue-list replay gives the same frames |
| 3.4 | Reconnect + `snapshot` | §2.3 | Opus | Wi-Fi off 10 s → resumes at the same step |

## Block 4: the brain
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 4.1 ⚑ | `SpeechProvider` + `sarvam`, `device`, `fake` adapters; mic capture, levels, VAD; mic gate | §5–6 | Opus | Fake drives a session; mic gate test passes; `sarvam` hears Telugu on the phone |
| 4.2 ⚑ | Matching: transliteration, phonetic key, bands, collision guard, partial early-accept | §7 | Opus | All §7.5 vectors + fixtures pass |
| 4.3 ⚑ | State machine + timers + turn logic + turn log | §8–9 | Opus | Every transition row hit by a scripted test |
| 4.4 | `wispr` adapter (parent) + plan parser + `plan` fallback | §6.3, §10 | Opus | All three plan phrasings work; never used without confirmation |
| 4.5 | Levels + word results + summary template + JSON export | §11 | Sonnet | Numbers match a scripted session |

## Block 5: phone screens (follow `03-screens.html`)
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 5.1 ⚑ | Consent (plain text), add child (nickname, age band, language) | §19 | Sonnet | No child screen without consent |
| 5.2 ⚑ | Plan screen with live transcript + provider badge + confirm card | §10 | Sonnet | Confirm required |
| 5.3 ⚑ | Child-mic screen: hold-to-talk, wobble when the gate is closed, skip, two pictures | §5, §9 | Sonnet | Usable by a 4-year-old in a hallway test |
| 5.4 | Controls: daily limit, pause, listen mode, provider order, recalibrate, delete everything | §14, §8 | Sonnet | Pause freezes the TV; delete clears everything |
| 5.5 ⚑ | Summary screen + spoken summary | §11 | Sonnet | Matches the template |
| 5.6 | Tier 2 static screens + roadmap | — | Sonnet | Reachable; no writes |

## Block 6: demo hardening
| # | Task | LLD | Model | Done when |
|---|---|---|---|---|
| 6.1 ⚑ | Full slice on the real phone + TV + pocket router, twice in a row | all | Opus | No restart; turn-log median ≤ 0.8 s |
| 6.2 ⚑ | Brief acceptance tests 1–6 | §20 | Opus | All pass twice; written in README |
| 6.3 | Fallback drills: STT off → tap; TV unplugged → phone summary; plan fallback off → category buttons | §18 | Sonnet | Demo survives each |
| 6.4 | Privacy check: no audio/transcripts stored or logged; vendor terms written down | §19 | Opus | Checklist passes |
| 6.5 | Pitch: "Chikuu for every Indian family" slide + 3-minute script + backup screen recording | — | Sonnet | Timed under 3 min |

**Critical path:** 0.1 → 0.2 → 4.1 → 4.2 → 4.3 → 6.1, in parallel with 0.3 → 2.1 → 2.3 → 2.4 → 3.2, joined by 0.4 → 1.2 → 3.1.
**Cut order if late:** Hindi (keep it as one word to show it works) → second friend live → `wispr` adapter (keep the plan by Sarvam) → reconnect/snapshot → calibration (use a fixed 120 ms). **Never cut:** pairing by code, one live friend with lip-sync, voice → reaction, kind retry, summary, goodnight.
