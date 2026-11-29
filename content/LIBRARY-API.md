# Content library API

For server and app developers. The library is **plain static files** built by `python studio/library_build.py` into `library/`.
Today `server/` serves it at `GET /library/...`; later the same folder goes to S3 + CDN with no change.
Scope: text, pictures and screen data. **Audio / voice / talk is a separate interface owned elsewhere** (the manifest keeps `"audio": null` reserved).

## 1. Files

```
library/manifest.json                 the one start file
library/packs/core-<h>.json           words, categories, friend lines, friend registry, voice list
library/packs/<topic-id>-<h>.json     one curriculum topic
library/images/graphic/<id>.webp      drawn pictures   (not built here; art pipeline)
library/images/real/<id>.webp         real photos
```
`<h>` = first 12 hex digits of the pack's sha256. A pack url never changes meaning. Same input gives the same bytes.

## 2. manifest.json

| field | meaning |
|---|---|
| `format` | 1. Bumped only for changes an old app cannot read. |
| `minApp` | lowest app library-reader version that can use this library (1). |
| `library` | 16 hex digits, hash of all pack hashes. Equal = nothing changed. |
| `languages` | `["en","te","hi","kn"]` |
| `images` | url templates: `graphic`, `real`, each with `{id}` (see section 4). |
| `core` | `{url, sha256, size}` of the core pack. |
| `topics[]` | one per curriculum folder (below). |
| `areas` | `[{id, name}]` the topic categories in display order; `name` is the English parent-side label (`numbers` = "Numbers & Maths"). Show `name`, filter by `id`. |
| `audio` | always `null`. Reserved. Ignore. |

Each topic: `id`, `title {en:text}` (parent side is English only, so only `en`), `ages [min,max]`, `area`, `day`, `months [..]`, `tradition [..]`, `region [..]`,
`languages [..]` (languages in which the WHOLE topic is playable), `counts {lessons, stories, entries, images}`,
`updated` (YYYY-MM-DD, last commit date, may be empty), and the pack ref `url`, `sha256` (of the file bytes), `size` (bytes).
`months`, `tradition` and `region` hold `"all"` or specific values.
`host` (optional, added 29 Nov): the friend id (`surya` | `vennela`, from the registry) who voices the WHOLE topic, praise and retries included. The user's favourite friend does not change it (favourite = free chat only). Apps that do not know `host` ignore it; no format bump.
`lang` (optional, added 29 Nov): `en` | `te` | `hi` | `kn` on a topic that belongs to one language (its rhymes, riddles, alphabet; every stories-* topic is `te`). Such a topic is written in that language ONLY, so `languages` is `[lang]`. Play it in `lang`, whatever the session language. No format bump.

## 3. Packs

Topic pack: `format`, the same tags as the manifest topic (`id title ages area months day tradition region host lang languages`), plus
`goal` (adult note, plain names, not tokenized), `activities [ids]`, `teacherNotes [text]`, `images`, `blocks`.

- `images`: `{imageId: {kind, graphic: bool, real: bool, shows}}`. `graphic`/`real` say which files are wanted. `shows` is the art brief.
- `blocks[]`: in play order. `type` is `lesson` (`n`, `title`), `review` (`title`), `block` (`title`) or `story`.
  Story blocks have `id`, `title {lang}` (`en` for the parent plus the language the child hears), `ages`, `value`, `source`, `context` (adult/model background, not shown to the child), `entries`.
- `entries[]`: `{kind, id, activity?, ...}`. Kinds and fields:
  - `SAY`, `KIND`: `text {lang}`
  - `ITEM`: `text {lang}`, `image`, `accept {lang:[answers]}`
  - `ASK`: `text {lang}`, `image?`, `answer`, `options [..]?`, `ideas?`
  - `PAGE`: `text {lang}`, `image` (story page)
  - `CHILD-ASKS`: `q {lang}`, `a {lang}` (the child asks, the friend answers)

  Unknown extra fields are plain text; apps must ignore fields they do not know. Audio fields (`sound`) are never emitted.

Core pack: `format`, `words` (the words.json list), `categories` (the categories.json object, `{"categories":[..]}`),
`lines {lang: {lang, lines:[{id, lang, role, tags, text}]}}` (friend lines; `role` is a friend id or a character role), and `characters`
(the friend registry, section 9), and `voices` (content/voices.json: the Sarvam voices a parent can pick, section 11). The builder strips every `audio` field from words.json and lines.json, so the core pack has no audio ids.

## 4. Image urls: one rule

Entry and pack images are **ids**. URL = `manifest.images.graphic` or `manifest.images.real` with `{id}` replaced, chosen from `pack.images[id]`:
use `graphic` if its `graphic` flag is true, else `real`. Relative to the library root. Example: `images/graphic/chhath-arghya.webp`.

Known inconsistency: `words.json` / `categories.json` keep their own paths (`word.image` = `images/mango.webp`, `category.image` = `images/cat_fruits.webp`),
and the core pack emits them unchanged. Curriculum uses the `graphic|real` rule. **Recommend unifying**: move words and categories to
`images/graphic/<id>.webp` so there is one rule. Until then the app uses each path as given.
A missing image file (404) is normal while art is being made: show a placeholder, never an error.

## 5. Phone update steps

1. `GET /library/manifest.json` (send `If-None-Match`; 304 = done). If `format` is above what the app reads, or `minApp` is above the app's reader version: stop, keep old data, ask for an app update.
2. If `library` equals the stored value: done.
3. For core and each topic, compare `sha256` with the one stored in SQLite. Different or missing = changed.
4. Download each changed pack. Verify its sha256 over the raw bytes and its `size`. Mismatch = discard that file.
5. Write all changed packs and the new manifest values in **one SQLite transaction** (the swap).
6. On any failure (network, hash, parse, write) roll back: keep the old data completely and retry next start.
7. In the same transaction, delete stored packs for topic ids no longer in the manifest.
8. The app works fully offline from SQLite. A first run with no network falls back to the bundled core.

## 6. Filters (on the phone; no child data is sent anywhere)

- age: show a topic when the child's age range overlaps `ages` (child 4-5, topic 3-6: shown).
- tradition: shown when the topic's `tradition` has `"all"` or any tradition the parent chose. Same for `region` (place).
- language: offer a topic only in the languages its `languages` lists. A `lang` topic is offered when the parent has its `lang` switched on (an English-rhymes topic shows in a Telugu session if English is on) and is played in `lang`.
- choices: the parent can also switch topics or areas on or off by hand.
- months: only the order of suggestions (topics matching the current month first). Never hides a topic.

## 7. Versioning

`format` changes only when old apps cannot read the files. `minApp` is the lowest reader version. An app whose reader version is below
`minApp` (or that sees a higher `format`) must not read the new files: it keeps its stored library, keeps working, and shows "update the app".
New optional fields can appear at any time without a bump: ignore what you do not know.

## 8. Cache headers (server/src/library.mjs; the same on S3/CDN)

| path | Cache-Control |
|---|---|
| `manifest.json` | `public, max-age=60, must-revalidate` |
| `packs/<id>-<12hex>.json` | `public, max-age=31536000, immutable` |
| `images/*` | `public, max-age=86400` |

All have an `ETag` (sha256 of the bytes) and `Access-Control-Allow-Origin: *`; `If-None-Match` gives 304.

## 9. Friend tokens

Text that names a friend holds `{id}` instead of the name: `{surya} laughs.`, `{surya}కి`. The app replaces `{id}` with
`characters.friends[].names[lang]` (fallback `en`) when it draws the text. Friends live in `content/characters.json`
(`id`, `gender`, `names`, `personality`, `role`, `art`). Renaming or replacing a friend = edit that file and rebuild. No curriculum edits.
Today: Surya (male) and Vennela (female).

Each friend also has a `voice` (in the core pack's `characters`, like the rest of the friend):

| field | meaning |
|---|---|
| `voice.speakers` | `{lang: Sarvam speaker id}`, e.g. `{"te": "kavitha_te_conversation"}`. A language not listed uses the backend default. |
| `voice.pitch` | -0.5 to 0.5 (Sarvam's limit) |
| `voice.pace` | 0.5 to 2.0 |
| `voice.loudness` | 0.1 to 2.5 |

`characters.voice_model` (`bulbul:v4-flash`) and `characters.voice_sample_rate` (24000) apply to every friend. `characters.voice_after` is for the audio build, not the app: lesson clips are played 15% slower (`lesson_stretch` 1.15, same pitch); a word said slowly after a hint is made at normal speed and then stretched by `slow_word_stretch` (1.4); the `.vis` lip-sync track is made after the stretch. A line is voiced by the friend who speaks it (its role), and a topic by its `host`. The build checks the ranges.
Known: Surya is gender `m`, but his three voices are female; his te/hi verb forms follow `m` (left for the native-speaker review).

- Reserved ids, never friend ids: `word`, `w`, `learned`, `practice` (placeholders the app already fills).
- Slot gender: a new friend must keep the slot's gender (m/f), or the te/hi/kn text needs a native review (verbs and adjectives agree).
- Case suffixes: a listed suffix right after the name stays outside the token (`సూర్యకి` becomes `{surya}కి`); `suffixes` per language in characters.json.
- Only lines whose English text names the friend are tokenized; other languages follow it.
- `not_friend_phrases` (per language): phrases that are NOT the friend, kept as plain text (`Surya Namaskar`, `Sun God, Surya`, `సూర్య భగవాన`).
  `deity_adjacent` (per language `before` / `after` word lists): a name next to those words (`Sun God`, `Lord`, `Dev`, `Namaskar`, భగవాన, దేవ, देव) is the Sun, not the friend.
  A new character adds its own entries in the same two places. Adult notes (`goal`, `context`) stay untokenized.

## 10. Audio

Audio / voice / talk is a separate interface owned elsewhere. This library carries no audio files; it carries only each
friend's `voice` settings (section 9) and the voice list `voices` in the core pack (section 11).

## 11. Parent's friend settings (rename and voice, on the phone only)

The parent can rename each friend and pick its voice. This is stored on the phone (like the filters in section 6),
never sent to a server, and changes nothing in the library.

Stored as `friendOverrides`:

```json
{"surya": {"names": {"en": "Chintu", "te": "చింటూ"},
           "voice": {"speakers": {"te": "pooja_te_conversation"}, "pitch": 0.1, "pace": 0.9, "loudness": 1.0}}}
```

- Every field is optional. Merge it over the core pack friend: `names[lang]` from the override, else the library name;
  each `voice` field from the override, else the library value. A friend id not in the core pack is ignored.
- Use the merged friend everywhere the name or voice is used: `Registry.render` (every `{id}` in topic and core text),
  captions, parent screens, and the `friends` packet sent to the TV, so the TV shows the new name too.
  A change applies at once (re-render the open screen); no rebuild, no sync.
- Names: the parent types the English name (required, 1-20 letters). A te/hi/kn name is optional; when it is empty
  the app shows the English name in that language too. Do not guess a script spelling.
- The new name keeps the friend's slot gender (`gender`): Telugu and Hindi verbs in the text follow it. Say so on the screen
  ("{old} is a boy in the stories; the new name will be talked about as a boy").
- Voice picker: `voices.speakers[lang]` from the core pack (`content/voices.json`). Show `suggested` ones first, the rest
  under "more voices", and `label`. Sliders: pitch -0.5..0.5, pace 0.5..2.0, loudness 0.1..2.5 (clamp).
  "Reset" removes the override. Sarvam does not say a voice's gender: the parent listens.
- Sample: `voices.sample[lang]` with `{name}` replaced by the friend's name. Until Sarvam audio is on the phone, speak it
  (and every line) with the phone's own voice, using the friend's pitch and pace (mapped onto the phone voice).
  The Sarvam speaker choice is kept and used once lines are spoken by Sarvam.
