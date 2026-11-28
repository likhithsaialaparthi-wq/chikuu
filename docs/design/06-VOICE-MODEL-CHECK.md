# Voice models: what supports Telugu, Hindi and translation (checked 28 Nov 2026)

Checked against official docs on 28 Nov 2026. **Yes** = seen in official docs. **?** = not shown in the docs (it may still exist). Re-check exact parameter names against the source page before writing code.

| Service | Telugu | Hindi | English mixed in | Translation | Live streaming | Notes |
|---|---|---|---|---|---|---|
| **Wispr Flow API** | ? (says "100+ languages", no list) | ? | ? | ? not documented | Yes (WebSocket, client tokens) | Needs an approved organisation ("exclusive access"). `dictionary_context` hints: yes. Built for adult dictation. Data retention: ? |
| **Sarvam `saaras:v4`** (speech → text) | Yes `te-IN` | Yes `hi-IN` | Yes: `mode=codemix` (English in Latin, Indic in script) | Speech → **English** only (`mode=translate`) | Yes (WebSocket, live partial results, `stream_type` fast) | Modes: `transcribe`, `translate`, `verbatim`, `translit` (roman output), `codemix`. Default silence end 1000 ms. Price ₹0.49/min; ₹100 free credit. Child accuracy: ? |
| **Sarvam `bulbul:v4-flash`** (text → speech) | Yes | Yes | — | — | Yes | 200+ voices, mp3/wav. **No word timestamps documented**, so lip-sync comes from our syllable rule + loudness. ₹2 per 1,000 chars |
| **Sarvam Translate** (`sarvam-translate:v1`) | ? for the te↔hi pair | ? | — | Yes (text) | — | 22 Indian languages + English; 2,000 chars per call |
| **Sarvam Transliterate** | Yes | Yes | — | — | — | Script → roman (`en-IN` target). Exactly what word matching needs |
| **Android built-in recogniser** | ? depends on the phone's language pack | ? | ? | No | Partial results yes | Confidence is optional (often missing). Cuts off after short pauses. On-device mode on Android 12+ |
| **Google Cloud `chirp_3`** | Yes (regions `us`/`eu`) | Yes | ? | No | Yes | Phrase sets (word hints) yes; short end-of-speech setting |
| **Gemini Live API** | Yes | Yes | ? | **Yes, live voice translation** | Yes | Preview models; custom vocabulary |
| **ElevenLabs** | TTS yes (`eleven_v3`); STT ? | Yes | ? | No | Yes | Telugu not listed for STT |
| **AI4Bharat IndicConformer / IndicTrans2** | Yes (open models) | ? | ? | IndicTrans2 yes | ? | Self-hosted; not for this weekend |
| **Claude** (text) | Not listed or scored; must test | Yes (Haiku 5.5 ~97% of its English score) | — | Yes (text) | — | Name source and target language in the prompt; check Telugu with a native speaker |

## What this means for Chikuu
1. **Child speech → text, main:** Sarvam `saaras:v4`, WebSocket, `te-IN`/`hi-IN`, `mode=codemix`. It's the only option confirmed for Telugu + Hindi + English mixing with live partials.
2. **Wispr Flow:** keep it as the sponsor adapter and test it first (task 0.1). Its Telugu/Hindi support is **not documented**, and it has no translation. Best use for the demo: the **parent's** voice commands and plan (adult speech, which is what Wispr is built for), if access is approved.
3. **Fallback:** Google `chirp_3` (needs a Google Cloud project), then the phone's built-in recogniser, then tap-to-answer.
4. **Voices:** Sarvam `bulbul:v4-flash` at build time. Lip-sync uses our syllable rule because Sarvam gives no timestamps.
5. **Translation:** no speech service translates Telugu ↔ Hindi speech directly, except Gemini Live (preview). For text, use Sarvam Translate, with Claude as a second opinion. A native speaker checks everything a child hears.
6. **Word matching:** Sarvam Transliterate at **build time** turns every alias into roman. At runtime, a small on-phone script → roman table handles the child's transcript (no extra network call).

Sources: api-docs.wisprflow.ai (quickstart, websocket_api, rest_api_transcribe); docs.sarvam.ai (models, saaras, bulbul, transliteration, realtime streaming, pricing); developer.android.com SpeechRecognizer; pub.dev speech_to_text; cloud.google.com Chirp 3 and supported languages; Gemini Live API capabilities; elevenlabs.io models; platform.claude.com multilingual support.
