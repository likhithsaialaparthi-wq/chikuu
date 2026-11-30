# Chikuu: all the content we need

Checklist for getting the central library ready. Follows `YEAR-PLAN.md` (12 months, festival blocks, ages 3–8).

**Who makes what**
- **You get ready**: pictures, songs that must be sung, family voices, approvals, and anything marked **YOU**.
- **Claude drafts** (you check): story text, questions, answers, context sheets, word lists, riddles. Marked **DRAFT**.
- **The studio makes automatically**: spoken audio (Sarvam), mouth tracks, keys, manifests. Marked **AUTO**.
  Nobody records ordinary speech by hand.

## 0. Do these first (order)

| Phase | When | What |
|---|---|---|
| **Submission** | Sun 29 Nov night | 2 items: Repeat after me (fruits + animals, done) and the story **Squirrel and the bridge** (Ramayana) |
| **Demo** | before the demo | + 1 riddle set, + the December pack (winter, Christmas, year book) |
| **Launch** | December | + January pack (Sankranti, Republic Day). After that, each month's pack is ready **one month ahead** |

## 1. Rules for every file

**Pictures (YOU, Gemini or own art)**
- Word cards: square **1024 × 1024**, `.webp`, one object, plain light background, no text in the picture.
- Story pages: **1920 × 1080** (TV), `.webp`, same style as our friends (Akka, Tammudu, Surya, Vennela).
- File names: lowercase English id, no spaces: `images/mango.webp`, `stories/squirrel-bridge/p01.webp`.
- Nothing copied from the internet, films or TV shows (copyright). Gemini or our own drawings only.
- Gentle: no blood, weapons pointing at anyone, scary faces. Demons look funny, not frightening.

**Text (DRAFT, you check)**
- Every line in **Telugu script, Hindi script and English**. Short: under 12 words a line for ages 3–6.
- Never say "wrong", never shame, never scare (the build checks the banned words automatically).

**Songs and rhymes (YOU)**
- The voice engine speaks; it cannot sing. A rhyme that needs a tune must be **sung and recorded**:
  phone voice recorder is fine, quiet room, `.m4a` or `.wav`, one file per rhyme.
- Only traditional rhymes (no film songs, no copyrighted songs).
- Rhymes that are chanted, not sung, can be spoken by the voice engine (AUTO).

## 2. Words (one month = about 20 new words, 240 a year)

Per word (DRAFT, you check spellings; picture is YOU):

| Field | Example |
|---|---|
| id | `mango` |
| picture | `images/mango.webp` |
| Telugu: script, roman, other ways a child says it | మామిడి పండు, mamidi pandu, [mamidi, maamidi] |
| Hindi: script, roman, other ways | आम, aam, [am] |
| English | mango, [mangoes] |
| month / category | May, fruits |

Word lists by month:
- **Jan** farm: cow, bull, hen, rice, sugarcane, kite, sun, rangoli, pot, farmer, tractor, field, sweets, flag…
- **Feb** body: eyes, ears, nose, mouth, hands, feet, teeth, soap, brush, doctor, milk, egg, vegetables…
- **Mar** colours: red, yellow, green, blue, pink, white, black, rainbow, colour powder, sweet, sour, bitter…
- **Apr** summer and Ramayana: bow, arrow, forest, river, bridge, squirrel, monkey, deer, bird, boat, crown…
- **May** fruits and travel: mango (done), banana (done), watermelon, jackfruit, grapes (done), train, bus, plane, bag, map…
- **Jun** rain: rain, cloud, umbrella, frog, puddle, boat, rainbow, school, book, pencil, bag…
- **Jul** plants and helpers: tree, leaf, flower, seed, root, doctor, police, teacher, farmer, postman…
- **Aug** family and country: amma, nanna, akka, anna, tammudu, chelli, didi, bhaiya, dadi, flag, rakhi, butter, flute…
- **Sep** Ganesha and school: elephant (done), mouse, laddu, modak, clay, lake, teacher, flower…
- **Oct** good wins: doll, lamp, drum, dance, flowers, king, queen, lion, bow…
- **Nov** lights: lamp, candle, light, dark, star, sweets, sparkler, moon, gift…
- **Dec** winter: cold, sweater, blanket, star, tree, gift, bell, cake, snow, bird…

## 3. Stories (about 1 a week = 48 a year, plus festival stories)

Per story you need (template, one folder per story):

| Part | Who | Detail |
|---|---|---|
| id, title (te / hi / en) | DRAFT | `squirrel-bridge`, "Squirrel and the bridge" |
| age band, month, tags | DRAFT | Middle (5–6), April, Hindu, Ramayana |
| story text | DRAFT | 6–10 short pages, each page 1–3 lines, in te / hi / en |
| pictures | **YOU** | one 1920×1080 picture per page (6–10) |
| 2–3 questions | DRAFT | "Who helped build the bridge?" + accepted answers (words, as in words.json) |
| 1 open question | DRAFT | "Why did the squirrel help?" + 4–6 good-answer ideas for Haiku to recognise |
| 5 likely child questions + prepared answers | DRAFT | "Why was Ravana bad?" → kind, short answer |
| **context sheet** for Claude | DRAFT | half a page: what happens, characters, the value (kindness, honesty…), words to use, topics to avoid |
| narration audio, mouth tracks | AUTO | from the text, per language |

Story list (by month in `YEAR-PLAN.md`). The most important ones:
- **Ramayana (Apr, Oct)**: young Rama; to the forest; **squirrel and the bridge** (first, for submission); Shabari's berries; Jatayu; Hanuman's leap; Rama comes home.
- **Krishna (Aug)**: butter pot; Govardhan hill; Krishna and Sudama; Kaliya (gentle).
- **Mahabharata (Jul, Big band)**: Arjuna and the bird's eye; Ekalavya.
- **Panchatantra (all year)**: thirsty crow; lion and mouse; monkey and crocodile; the talkative turtle; the blue jackal.
- **Jataka (May)**: the monkey king; the golden deer; the wise parrot.
- **Tenali Rama and Akbar–Birbal (all year, 6+)**: 6 each.
- **Vikram–Betal (Oct onwards, 7–8)**: 6 riddle stories.
- **Festival stories**: one per festival block (about 35, list in section 4).
- **Great Indians as children (Aug, Oct, Nov)**: Gandhi, Kalam, Sarojini Naidu, Bhagat Singh, Nehru, Ambedkar.
- **Other traditions**: Eid kindness story, Christmas story, Guru Nanak's sharing, Buddha's kindness. Get someone from that family background to check.

## 4. Festival blocks (about 35)

Per festival block:

| Part | Who | Detail |
|---|---|---|
| id, names (te / hi / en), tags (tradition, region) | DRAFT | `sankranti`, Hindu + Telangana + AP |
| **2027 date** | **YOU** (from a printed calendar or panchangam) | start = 10 days before |
| 1 story | DRAFT + YOU pictures | as in section 3 |
| 8–10 festival words | DRAFT + YOU pictures | kite, rangoli, sugarcane… |
| "What we do at home" lines | DRAFT | 4–6 lines: food, clothes, who we visit |
| 1 song or rhyme (optional) | **YOU record** | traditional only |
| 1 cover picture for the TV home screen | **YOU** | 1920×1080 |

Festivals: Sankranti/Pongal/Lohri, Republic Day, Vasant Panchami, Shivaratri, Holi, Eid al-Fitr, Ugadi, Ram Navami,
Baisakhi, Mahavir Jayanti, Easter, Ambedkar Jayanti, Buddha Purnima, Eid al-Adha, Mother's Day, Environment Day,
Yoga Day, Father's Day, Rath Yatra, Guru Purnima, Bonalu, Muharram, Independence Day, Raksha Bandhan, Janmashtami,
Varalakshmi Vratam, Onam, Telugu Language Day, Teachers' Day, Ganesh Chaturthi, Hindi Diwas, Milad-un-Nabi,
Bathukamma, Gandhi Jayanti, Navaratri/Dussehra, Diwali, Children's Day, Guru Nanak Jayanti, Chhath, Karthika Deepam, Christmas.

## 5. Rhymes, riddles, proverbs, games

| Item | How many | Who |
|---|---|---|
| Rhymes and songs (te / hi / en) | 30–50 (3–4 a month) | **YOU record** sung ones; chanted ones AUTO |
| Riddles (podupu kathalu, paheliyan) | 100 (8 a month), with answer word + picture | DRAFT, you check; pictures YOU |
| Proverbs (sametalu, muhavare), 7–8 only | 50, each with a 4-line mini story | DRAFT |
| "Chikuu says" moves | 30 actions | DRAFT (no pictures needed; friends act them) |
| Plan-my-day / pack-the-bag cards | 40 picture cards (toothbrush, bag, water bottle…) | DRAFT list, **YOU pictures** |
| Shop game items with prices | 30 items | DRAFT, pictures reuse word cards |
| Counting scenes (1–10 objects in a picture) | 24 (2 a month) | **YOU pictures** |
| Odd-one-out sets (4 pictures each) | 60 | DRAFT, pictures reuse word cards |

## 6. Friends, screens and voices

| Item | Who | Detail |
|---|---|---|
| Friend art: Akka, Tammudu, Surya, Vennela (mouth shapes, poses) | **YOU** (Gemini) + art session | `art/` folder, other session owns it |
| Festival outfits for friends (optional) | **YOU** | e.g. kurta for Diwali, sweater for December |
| Home screen backgrounds per month | **YOU** | 12 pictures, 1920×1080 |
| Voice per friend | done (29 Nov) | `voice` block per friend in `content/characters.json` (speaker per language, pitch, pace, loudness) |
| Family voice stories | parents | recorded in the parent app later |

## 7. For Claude (DRAFT, you approve once)

- **Rules card**: who each friend is, how they speak (short, kind, mixed languages like the child), never "wrong",
  never scary, never asks for personal details, says "let's ask amma/nanna" for hard topics.
- **Topics to avoid list**: violence details, death details, religion comparisons, politics, body/private questions
  (answer: "ask amma or nanna"), anything about strangers or meeting.
- **Context sheet** per story / block / game (section 3).
- **Learning-notes format**: what Claude may remember about a child (words known, favourite stories, what was hard),
  and what it must never keep (recordings, full conversations, addresses, school names).

## 8. Parent settings (DRAFT, the app team builds the screen)

- Traditions to show: Hindu / Muslim / Christian / Sikh / Buddhist-Jain / all.
- Region: Telangana / Andhra Pradesh / North India / other.
- Languages: first language, second language.
- Child: age band, birthday, session length, allowed times.
- Topics on or off: epics, safety lessons, great Indians.

## 9. One-time decisions only you can make

1. Hosting: AWS account and keys (library files + small API server, Mumbai).
2. The four Sarvam voices.
3. Who checks Telugu and Hindi (even a quick read by a family member helps).
4. Who checks Muslim, Christian and Sikh stories.
5. The 2027 festival dates from a calendar you trust.
