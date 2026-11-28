# Chikuu: which Claude model does which job (over the API)

> **Update after review 2 (28 Nov):** for the **demo**, the only live Claude call is `plan` (Haiku 5.5, thinking disabled, effort low, one fixed schema, 1.8 s timeout, no retries). `judge`, story `tidy` and translation are **Tier 2** (after the demo), because repeat-after-me is decided by rules. Prompt caching is not used: the prompts are smaller than the minimum cacheable size. The exact call settings are in `08-LOW-LEVEL-DESIGN.md` section 13; where this file differs, section 13 wins.

*28 Nov 2026. Model ids and prices are from Anthropic's model table (cached 3 Nov 2026); check `GET /v1/models` before launch.*

## Ground rules
1. **Claude never hears the child.** Only transcript text goes to Claude, never audio. Nicknames are replaced with `{child}` before sending.
2. **Claude never writes what a child hears live.** At runtime it only *chooses* from pre-written reply ids or *tidies the child's own words*. Everything a child hears was written ahead of time and approved by a person.
3. **Every runtime call has a rules-based fallback and a hard timeout.** If Claude is slow, refuses or fails, the session carries on (rules verdict, or tap-to-answer).
4. **Keys live only in Supabase Edge Function secrets.** The phone calls our Edge Functions; it never holds an Anthropic key.
5. **Structured outputs everywhere** (`output_config.format` with a JSON schema), so the app parses a guaranteed shape. No assistant prefill (not supported on current models).

## Models available (Anthropic API)
| Model | Id | Price in / out per 1M tokens | Use it for |
|---|---|---|---|
| Claude Haiku 5.5 | `claude-haiku-5-5` | $0.10 / $0.50 | Fast, cheap runtime choices |
| Claude Sonnet 5.5 | `claude-sonnet-5-5` | $2 / $10 | Careful language work at runtime, content checks |
| Claude Opus 5.5 | `claude-opus-5-5` | $4 / $20 | Build-time writing and translation drafts, design and code work |

## Runtime jobs (live, in a child's or parent's session)
All run in Supabase Edge Functions (TypeScript, official `@anthropic-ai/sdk`).

| Job | Edge Function | Model, settings | Input → output | Timeout → fallback |
|---|---|---|---|---|
| **Judge an open answer** (odd one out "why", story choice said in free words, "Did you say…?" yes/no when rules are unsure) | `judge` | Haiku 5.5, effort `low`, max_tokens 256 | transcript + expected options + reply ids → `{verdict: "match"\|"close"\|"no", option_id, reply_id}` (reply_id must be one of the given ids) | 1.5 s → rules verdict "close", then two pictures to tap |
| **Understand the parent's plan** when the plain rules don't match ("aaj sirf fruits aur thoda animals") | `plan` | Haiku 5.5, effort `low`, max_tokens 256 | transcript + category list → `{categories: [...], minutes?: n, confident: bool}` | 2 s → show category buttons to tap |
| **Tidy the child's own story** into 3–5 lines | `tidy` | Sonnet 5.5, effort `low`, max_tokens 1024, `fallbacks: "default"` | transcript (te/hi script) → `{lines, tags, flagged, flagReason}`; code (not Claude) checks every word against the child's own words by phonetic key | 8 s → show the raw transcript as the page |
| **Translate the summary for a grandparent or second parent** (optional, parent asks) | `translate` | Haiku 5.5, effort `low` | template summary text → same text in te / hi / en | 3 s → send the English template |

Why Haiku for the live choices: the child is waiting. Haiku at low effort with a tiny prompt answers in well under a second and costs a fraction of a paisa per call. Thinking is turned off for these short choices (allowed on Haiku 5.5 at effort high or below), so the 256-token limit is never used up by thinking.

Why Sonnet for story tidy: it must keep the child's own Telugu or Hindi words in clean script and add nothing. That is careful language work, and the child is already waiting for a "drawing", so a few seconds is fine.

The summary itself is **never** written by Claude. It comes from a fixed template in the language files.

## Build-time jobs (Content Studio, on the laptop, no child data)
Run with the **Message Batches API** (half price, results within hours) where nothing is urgent.

| Job | Model, settings | Output | Human check |
|---|---|---|---|
| Draft friend lines, prompts and kind feedback in te / hi / en | Opus 5.5, effort `high` | `lines.json` drafts with role, tone and length limits | Native speaker approves every line |
| Translate approved lines into a new language (Tamil, Kannada…) | Opus 5.5, effort `high` | new `content/<lang>/` files | Native speaker approves |
| Word aliases: other spellings, script forms, English-in-script, common child mispronunciations | Sonnet 5.5, effort `medium` | `aliases` arrays in `words.json` | Spot-check; unit tests run on every alias |
| Story drafts with one choice point | Opus 5.5, effort `high` | `stories/*.json` | Parent-panel approval before any child hears it |
| Child-safety check of every line and story (age 3–8, no fear, no shame, no "wrong") | Sonnet 5.5, effort `medium` | pass/fail + reason per line | Failed lines go back to a person |
| Gemini prompts for character parts (mouth shapes, poses) | Sonnet 5.5 | prompt text per part | You run Gemini and approve images |
| Test transcripts for the matcher (noisy, code-mixed, mis-heard) | Sonnet 5.5 | `test/fixtures/transcripts.json` | Reviewed once |

## Development (Claude Code)
- **Opus 5.5:** architecture, protocol, voice pipeline, state machine, puppet engine core, reviews.
- **Sonnet 5.5:** screens, content files, scripts, tests.
- **Haiku 5.5:** lookups, running test suites.

## Call settings (Edge Functions)
- `thinking`: left at the model default (adaptive). Depth is controlled with `output_config.effort`.
- Opus 5.5 and Sonnet 5.5 calls send `fallbacks: "default"` with beta `server-side-fallback-2026-07-01`, so a safety refusal is retried on a fallback model automatically. Haiku 5.5 has no server-side fallback, so our rules fallback covers it.
- Always check `stop_reason` before reading content (`refusal`, `max_tokens`).
- SDK retries: `maxRetries: 0` at runtime with an SDK timeout just under the app's timeout (the child is waiting); default 2 at build time.
- Log only: function name, model, latency, token counts, verdict. Never the transcript.

## Cost per session (rough)
A 15-minute session makes at most ~10 judge calls (~600 tokens each) plus one story tidy (~2,000 tokens). That is roughly **$0.001–0.01 per session**. Speech services cost more than Claude.
