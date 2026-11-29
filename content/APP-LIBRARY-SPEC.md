# App-side library spec (for the Flutter session)

Files and rules: `content/LIBRARY-API.md` (read it first). This file lists the exact app changes. Scope: text, pictures, screen data.
Audio / voice / talk is a separate interface owned elsewhere; do not touch it here and ignore `manifest.audio` (null) (the core pack carries no audio ids).

## 1. Where it hooks in today

- `apps/phone/lib/app/content.dart`: `Content.load()` reads `assets/content/words.json` and `categories.json` via `rootBundle`. `Content.word()`, `wordsIn()`.
  `lineTexts` holds the friend lines as constants with `{w}`, `{learned}`, `{practice}` placeholders (the greeting hardcodes "Surya").
- `apps/phone/lib/main.dart`: `main()` does `Content.load()` then `AppController(prefs, content)`.
- `apps/phone/lib/app/controller.dart`: owns `content`; `word(id)`, `wordName(id)`.
- `apps/phone/lib/child/word_card.dart`: no images yet; coloured tile + emoji (`wordEmoji`) + word.
- `apps/tv/lib/main.dart`: loads `assets/content/words.json` itself; `static const FriendRenderer friend = Surya2D();` passes one `friend` to `Stage`.
- `apps/tv/lib/stage/stage.dart`: `FriendRenderer.build(context, model, actor)`; `Surya2D` ignores `actor`.
- `apps/phone/pubspec.yaml`: has `shared_preferences`, `http`; assets `assets/surya.png`, `assets/content/`.

## 2. Dependencies (phone)

Add `drift`, `drift_flutter` (or `sqlite3_flutter_libs`), `path_provider`, `crypto` (sha256), dev: `drift_dev`, `build_runner`.
Use drift: typed queries, transactions and migrations are what the update steps need. (No strong reason found to use anything else.)
Keep `shared_preferences` for small settings.

## 3. Tables (drift)

```
LibraryMeta   key TEXT PK, value TEXT          -- 'library' (manifest hash), 'format', 'minApp', 'etag', 'fetchedAt'
Packs         id TEXT PK                        -- 'core' or topic id
              sha256 TEXT, size INT, url TEXT, body BLOB/TEXT   -- the verified pack JSON, exactly as downloaded
Topics        id TEXT PK                        -- one row per manifest topic: filter columns, no pack body needed
              titleJson TEXT, agesMin INT, agesMax INT, area TEXT, day TEXT,
              monthsJson TEXT, traditionJson TEXT, regionJson TEXT, languagesJson TEXT,
              entries INT, updated TEXT
Characters    id TEXT PK, gender TEXT, namesJson TEXT, artJson TEXT, personality TEXT, role TEXT   -- from core pack
ImageCache    id TEXT PK, kind TEXT ('graphic'|'real'), path TEXT NULL, status INT (0 ok, 1 missing/404), checkedAt INT
```
Pack body stays one JSON blob (parsed to models on demand and cached in memory); topic filter columns are duplicated in `Topics` so the parent
screen and home list never parse packs. Words and categories come from the core pack blob (parsed once at startup).
Images are files in the app documents folder `library/images/<kind>/<id>.webp`, downloaded lazily when first shown; `ImageCache` remembers 404s (retry after 1 day).

## 4. Dart models (`apps/phone/lib/library/models.dart`)

```dart
class TopicTags { String id; Map<String,String> title; int agesMin, agesMax; String area, day;
  List<String> months, tradition, region, languages; String sha256, url; int size; }
class Manifest { int format, minApp; String library; List<String> languages;
  Map<String,String> imageUrls; PackRef core; List<TopicTags> topics; }
class PackRef { String url, sha256; int size; }
class Friend { String id, gender; Map<String,String> names; Map<String,String> art; String personality, role;
  String name(String lang) => names[lang] ?? names['en']!; }
class Registry { List<Friend> friends; String render(String text, String lang); }  // {id} -> name
class ImageRef { String id; String kind; bool graphic, real; String shows; }
class Entry { String kind, id; String? activity, image, answer; Map<String,String> text, q, a;
  Map<String,List<String>> accept; List<String> options; }   // unknown fields ignored
class Block { String type; int? n; String? title; String? id; Map<String,String>? storyTitle; List<Entry> entries; }
class TopicPack { TopicTags tags; String goal; List<String> activities, teacherNotes;
  Map<String,ImageRef> images; List<Block> blocks; }
class CorePack { List<Word> words; List<Category> categories; Map<String, List<LineDef>> lines; Registry characters; }
class LineDef { String id, role; List<String> tags; String text; }
```
Reuse the existing `Word` (chikuu_core) and `Category`. Parse with tolerant `fromJson` (missing optional = null/empty).
Unit-test every `fromJson` against a real built pack.

## 5. LibrarySync service (`apps/phone/lib/library/library_sync.dart`)

```dart
class LibrarySync {
  LibrarySync(this.db, this.http, this.baseUrl, this.bundledCore);
  Future<SyncResult> sync();   // steps 1-8 of LIBRARY-API.md section 5; never throws to the UI
}
enum SyncResult { upToDate, updated, offline, appTooOld, failed }
```
- `sync()`: GET manifest with stored etag; `format`/`minApp` check (reader version constant `kLibraryReader = 1`); diff sha256 against `Packs`;
  download changed packs, verify sha256 + size over raw bytes; one `db.transaction` that upserts `Packs`, `Topics`, `Characters`, `LibraryMeta`
  and deletes unlisted ids. Any exception: transaction rolls back, old data stays, return `failed`/`offline`.
- Never block start-up: `sync()` runs in the background after the first frame; UI re-reads when it returns `updated`.
- First run, no network, empty DB: use the bundled core (`assets/library/core.json`, a copy of the current core pack; add to `assets:`) so words,
  categories and friend lines still work; topics list is empty until the first successful sync. Optionally also bundle a small starter topic.
- Base URL: a build setting (`LIBRARY_URL`), same value for our server and later S3/CDN.

## 6. Plugging in

- `Content.load()` becomes `Content.load(LibraryStore store)`: read the core pack from the DB (else the bundled asset), build `words`, `categories`,
  `registry`, and the line texts from `core.lines` (replacing the hardcoded `lineTexts` + "Surya" greeting; keep the constant map as last-resort fallback).
  Add `Content.topics(filter)` and `Future<TopicPack> topicPack(id)`.
- `main.dart`: open the DB, create `LibrarySync`, `Content.load(store)`, `runApp(...)`, then `unawaited(sync.sync())`.
- `AppController`: hold `LibraryStore` and `ParentFilter`; expose `suggestedTopics()` and `renderText(String, lang)`; on `updated`, reload content and `notifyListeners()`.
- TV (`apps/tv/lib/main.dart`): it cannot read the phone DB. The phone sends the friend registry (ids, names, art keys) to the TV in the existing session link
  handshake; the TV falls back to a bundled copy of `characters.json` when not given one. Replace its own words.json load the same way if it needs words.

## 7. Parent filter screen (`apps/phone/lib/parent/library_filter_screen.dart`)

Inputs, stored in `shared_preferences` on the phone only (never sent): child age(s) (1-8, from the existing child profile if present);
traditions (multi-select, from the values present in the manifest `tradition` lists, always including "all");
place / region (multi-select, same way); languages (from `manifest.languages`); topic or area on/off switches (areas listed from `manifest.areas`, shown by `name`); "update library now" button with last-sync time.
`ParentFilter.matches(TopicTags, lang)`: age ranges overlap AND (tradition has "all" or intersects choices) AND (region has "all" or intersects choices)
AND (lang in `languages`, or the topic has `lang` and the parent has that language on; it then plays in `lang`) AND not switched off. Month: sort key only (current month first), never a filter. Pure function; unit-test it.

## 8. Token substitution at render time

`Registry.render(text, lang)` replaces `{id}` with `names[lang]` (fallback `en`) for every friend id in the registry; it leaves `{word}`, `{w}`, `{learned}`,
`{practice}` and unknown `{x}` alone (the existing code fills those afterwards). Call it at the last step before showing or speaking text, on phone
captions, TTS text and the text sent to the TV. Do not hardcode "Surya" or "Vennela" anywhere in Dart; take names and the greeting speaker from the registry.

## 9. Placeholder pictures

`LibraryImage(id, kind, {size})` widget: file in documents folder, else try download, else placeholder: for a word, today's coloured tile + emoji (`WordCard`);
for a scene/story page, a soft tile with the picture's `shows` brief shortened to one line (parents/devs see what is missing) plus the entry text.
A 404 sets `ImageCache.status = 1`. Never show an error, never block the lesson on a picture. Words and categories use the paths in the core pack as given (see LIBRARY-API.md section 4).

## 10. TV renders both friends from the registry

Today `friend = const Surya2D()` and `actor` is ignored. Change: `FriendRenderer` stays; add `FriendRegistryRenderer implements FriendRenderer` that looks up
`actor` (a friend id) in the registry and draws that friend's art (`art` keys: neutral, happy, thinking, surprised, cheer, wave, sleep; map `StageModel` pose to the key,
fallback neutral). Art files come from `characters.json` `art` ids (bundled `assets/friends/<id>.png`, or library images later; placeholder circle with the
first letter of the name if missing). Scenes with two friends (`RoomScene`, `TwoChoiceScene`) place the speaker in front and the other beside, both visible;
`Surya2D` becomes the drawing used for the friend whose art is missing (or for `surya`) until final art exists. A new friend must need no Dart change.

## 11. Tests to write

- models: `fromJson` for manifest, core, one topic pack (use a built `library/` sample copied to `test/fixtures`).
- LibrarySync with a fake HTTP and in-memory drift DB: first sync; second sync with nothing changed makes no pack downloads; one changed pack downloads only that pack;
  bad sha256 keeps old data; network error mid-way keeps old data (transaction rolled back); topic removed is deleted; `minApp` too high returns `appTooOld` and changes nothing.
- offline first run uses the bundled core.
- `ParentFilter.matches` (age overlap edges, "all", intersect, language, switched off, months only sort).
- `Registry.render`: names per language, unknown `{x}` untouched, `{surya}కి` -> `సూర్యకి`.
- widget: `LibraryImage` shows the placeholder on missing file; TV stage draws both friends from a two-friend registry and a renamed friend with no code change.

## 12. Audio

Audio / voice / talk is a separate interface owned elsewhere. This work neither adds nor changes it.

Parent side is English only (29 Nov, user decision): every parent screen shows `title.en`, area `name`, goals and notes in English; no te/hi/kn titles exist for topics. Child-facing text keeps its language: LANG topics (rhymes, riddles, alphabets; all stories in Telugu) play in their `lang`.
